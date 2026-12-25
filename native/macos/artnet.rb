# frozen_string_literal: true
require 'socket'
require 'ipaddr'
require 'json'
require 'securerandom'
require 'webrick'
require_relative 'routing'
require_relative 'updater'
require_relative 'scene_ai'

module ArtNet
  PORT = 6454
  ID = "Art-Net\0".b.freeze

  # Pro DJ Link: https://djl-analysis.deepsymmetry.org/djl-analysis/vcdj.html
  # Only master tracking announces a listener. Never send transport, sync or takeover commands.
  class DJLink
    MAGIC = 'Qspt1WmJOL'.b.freeze

    def self.parse(packet)
      return nil unless packet.bytesize == 96 && packet[0, 10] == MAGIC &&
        packet.getbyte(10) == 0x28 && packet.getbyte(32) == 0 && packet[34, 2].unpack('n')[0] == 60
      player = packet.getbyte(33)
      beat = packet.getbyte(92)
      pitch = packet[85, 3].unpack('C3').inject(0) { |value, byte| (value << 8) | byte }
      raw_bpm = packet[90, 2].unpack('n')[0]
      bpm = raw_bpm * pitch / 104857600.0
      return nil unless player.between?(1, 6) && beat.between?(1, 4) &&
        raw_bpm != 65_535 && pitch.between?(1, 2_097_152) && bpm.between?(30, 300)
      { player: player, beat: beat, bpm: bpm.round(2), name: packet[11, 20].delete("\0").force_encoding('UTF-8').scrub }
    end

    # Status is unicast. Discover a CDJ on a local broadcast network before
    # announcing our own IP and MAC to that network (including link-local LANs).
    class MasterLink
      attr_reader :source, :lan, :number

      def initialize
        @peers = {}
        @decks = {}
        @discovery = UDPSocket.new
        @discovery.bind('0.0.0.0', 50_000)
        @status = UDPSocket.new
        @status.bind('0.0.0.0', 50_002)
        @status.setsockopt(Socket::SOL_SOCKET, Socket::SO_BROADCAST, 1)
      rescue SystemCallError
        close
        raise
      end

      def close
        [@discovery, @status].compact.each { |socket| socket.close unless socket.closed? }
      end

      def self.interface_for(ip)
        addresses = Socket.getifaddrs
        addresses.each do |item|
          next unless item.addr&.ipv4? && item.broadaddr&.ipv4? && item.netmask
          local = item.addr.ip_address
          next if item.addr.ipv4_loopback? || ip == local
          subnet = IPAddr.new(local).mask(item.netmask.ip_address)
          next unless subnet.include?(ip)
          mac = hardware_address(addresses, item.name)
          next unless mac && mac.bytesize == 6 && mac != "\0".b * 6
          return { ip: local, broadcast: item.broadaddr.ip_address, mac: mac,
                   subnet: subnet, index: item.ifindex }
        end
        nil
      end

      def self.hardware_address(addresses, name)
        family = Socket.const_defined?(:AF_LINK) ? Socket::AF_LINK : Socket::AF_PACKET
        link = addresses.find { |item| item.name == name && item.addr&.afamily == family }
        return unless link
        bytes = link.addr.to_sockaddr
        if RUBY_PLATFORM.include?('darwin')
          # sockaddr_dl: the interface name precedes the hardware address.
          return bytes.byteslice(8 + bytes.getbyte(5), 6) if bytes.getbyte(6) == 6
        elsif bytes.getbyte(11) == 6
          return bytes.byteslice(12, 6) # Linux sockaddr_ll
        end
        nil
      end

      def players
        @peers.values.map(&:first).select { |id| id.between?(1, 6) }.uniq.sort
      end

      def decks
        @decks.values.map { |report| report[:device] }.sort_by { |device| device[:player] }
      end

      def self.announcement(lan, number)
        MAGIC + [6, 0].pack('CC') + 'NullLight'.ljust(20, "\0") +
          [1, 2, 54, number, 1].pack('CCnCC') + lan[:mac] +
          IPAddr.new(lan[:ip]).hton + [2, 0, 0, 0, 1, 0].pack('C*')
      end

      def discover(packet, ip, time)
        return unless packet.bytesize == 54 && packet.start_with?(MAGIC) && packet.getbyte(10) == 6 &&
          packet[34, 2].unpack('n').first == 54 && packet[44, 4].bytes.join('.') == ip
        number = packet.getbyte(36)
        return if @lan && (@lan[:ip] == ip || !@lan[:subnet].include?(ip))
        if number.between?(1, 6) && packet[12, 20].match?(/\A(?:CDJ|XDJ)-/)
          unless @lan
            @lan = self.class.interface_for(ip)
            return unless @lan
            # macOS can otherwise route 169.254 broadcasts through Wi-Fi.
            @status.setsockopt(Socket::IPPROTO_IP, 25, @lan[:index]) if RUBY_PLATFORM.include?('darwin') # IP_BOUND_IF
            @next_announce = time + 1.6
          end
          @last_deck = time
        end
        return if !@lan && @peers.size >= 64 && !@peers.key?(ip)
        @peers[ip] = [number, time]
        if @number == number
          @number = @source = nil
          @next_announce = time + 1.6
        end
      end

      def report(packet, ip, time)
        return unless @number && packet.bytesize.between?(208, 512) &&
          packet.start_with?(MAGIC) && packet.getbyte(10) == 0x0a &&
          packet[34, 2].unpack('n').first == packet.bytesize - 36
        player = packet.getbyte(33)
        return unless player.between?(1, 6) && packet.getbyte(36) == player && @peers[ip]&.first == player
        key = [ip, player]
        flags = packet.getbyte(0x89)
        master = (flags & 0x20) != 0 && !packet.getbyte(0x9f).between?(1, 6)
        track_id = packet[0x2c, 4].unpack('N').first
        position = packet[0xa0, 4].unpack('N').first
        tempo = packet[0x92, 2].unpack('n').first
        pitch = packet[0x8c, 4].unpack('N').first & 0xffffff
        bpm = tempo * pitch / 104857600.0
        device = {
          player: player, playing: (flags & 0x40) != 0, synced: (flags & 0x10) != 0,
          sourcePlayer: packet.getbyte(0x28), slot: packet.getbyte(0x29),
          trackId: track_id.between?(1, 0xfffffffe) ? track_id : nil,
          trackNumber: packet[0x32, 2].unpack('n').first,
          trackBeat: position.between?(1, 0xfffffffe) ? position : nil,
          bpm: tempo != 65_535 && bpm.between?(30, 300) ? bpm.round(2) : nil
        }
        @decks[ip] = { device: device, updated: time, master: master }
        if master
          return if @source && @source != key && time - @last_master < 0.3
          @source = key
          @last_master = time
        elsif @source == key
          # A new master may have reported first during this handoff.
          successor = @decks.select { |_, deck| deck[:master] && time - deck[:updated] < 0.3 }.max_by { |_, deck| deck[:updated] }
          @source = successor && [successor.first, successor.last[:device][:player]]
          @last_master = successor.last[:updated] if successor
        end
      end

      def drain(socket, time)
        64.times do
          item = socket.recvfrom_nonblock(2048, exception: false)
          break if item == :wait_readable
          yield item[0], item[1][3], time
        end
      end

      def tick(time)
        drain(@discovery, time) { |packet, ip, stamp| discover(packet, ip, stamp) }
        @peers.delete_if { |_, entry| time - entry.last > 5 }
        if @lan && time - @last_deck > 5
          @lan = @number = @source = nil
          @peers.clear
          @decks.clear
        end
        if @lan && time >= @next_announce
          occupied = @peers.values.map(&:first)
          @number ||= (7..15).find { |id| !occupied.include?(id) }
          raise IOError, 'Keine freie Pro-DJ-Link-Nummer für NullLight.' unless @number
          @status.send(self.class.announcement(@lan, @number), 0, @lan[:broadcast], 50_000)
          @next_announce = time + 1.5
        end
        drain(@status, time) { |packet, ip, stamp| report(packet, ip, stamp) }
        @decks.delete_if { |ip, state| time - state[:updated] >= 1.5 || @peers[ip]&.first != state[:device][:player] }
        @source = nil if @source && (time - @last_master >= 1.5 || @peers[@source.first]&.first != @source.last)
      end
    end

    def initialize
      @lock = Mutex.new
      @sequence = 0
      @pending_beats = {}
      @error = nil
    end

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def status
      @lock.synchronize { status_unlocked }
    end

    def status_unlocked
      age = @last && now - @last
      { enabled: !!@socket, connected: !!(@socket && age && age < 3),
        sequence: @sequence, selectedPlayer: @player || 'master', device: @device, error: @error,
        masterPlayer: @link&.source&.last, players: @link&.players || [], decks: @link&.decks || [],
        linkInterface: @link&.lan&.fetch(:ip), beatAgeMs: age && (age * 1000).round }
    end

    def enable(input)
      player = input.fetch('player')
      unless player == 'master' || (player.is_a?(Integer) && player.between?(0, 6))
        raise ArgumentError, 'Bitte Tempo-Master, ersten aktiven Player oder Player 1 bis 6 wählen.'
      end
      @lock.synchronize do
        close_sockets
        @player = player
        @error = nil
        begin
          @socket = UDPSocket.new
          @socket.bind('0.0.0.0', 50_001)
          @link = MasterLink.new if player == 'master'
        rescue SystemCallError, IOError => error
          close_sockets
          raise ArgumentError, "Pro DJ Link kann UDP-Port #{player == 'master' ? '50000–50002' : '50001'} nicht öffnen: #{error.message}"
        end
        status_unlocked
      end
    end

    def close_sockets
      @socket.close if @socket && !@socket.closed?
      @link&.close
      @socket = @link = @last = @device = nil
      @pending_beats.clear
    end

    def stop
      @lock.synchronize do
        close_sockets
        @error = nil
        status_unlocked
      end
    end

    def receive(packet, ip, time = now)
      value = DJLink.parse(packet)
      return unless value
      if @link
        if @link.source != [ip, value[:player]]
          @pending_beats[value[:player]] = [packet, ip, time] if @link.players.include?(value[:player])
          return
        end
        # Two synced decks may report the same pulse either side of a handoff.
        return if @last && time - @last < 30.0 / value[:bpm]
      else
        return unless @player == 0 || @player == value[:player]
        return if @last && time - @last < 3 && @device && [@device[:ip], @device[:player]] != [ip, value[:player]]
      end
      return if @last && time - @last < 0.08
      @last = time
      @device = value.merge(ip: ip)
      @sequence += 1
    end

    def tick
      @lock.synchronize do
        return false unless @socket
        if @link
          previous = @link.source
          @link.tick(now)
          if @link.source && @link.source != previous
            # A beat can precede the new deck’s first unicast master report.
            queued = @pending_beats.delete(@link.source.last)
            if queued && queued[1] == @link.source.first && now - queued[2] < 0.18
              receive(queued[0], queued[1], queued[2])
            end
          end
        end
        64.times do
          incoming = @socket.recvfrom_nonblock(2048, exception: false)
          break if incoming == :wait_readable
          packet, peer = incoming
          receive(packet, peer[3])
        end
        true
      rescue SystemCallError, IOError => error
        close_sockets
        @error = "Pro DJ Link unterbrochen: #{error.message}"
      end
    end
  end

  # The Mac build embeds the standalone page in the existing update payload.
  VISUAL_PAGE = nil
  class VisualServer
    def initialize(page_path, dj)
      @path = File.join(File.dirname(page_path), 'Bounce.html')
      @dj = dj
      @lock = Mutex.new
    end

    def status
      @lock.synchronize { { url: @url } }
    end

    def start(ip)
      raise ArgumentError, 'Lokale Netzwerkadresse auswählen.' unless ArtNet.interfaces.any? { |item| item[:ip] == ip }
      @lock.synchronize do
        return { url: @url } if @url
        page = VISUAL_PAGE || File.binread(@path)
        key = SecureRandom.hex(24)
        server = WEBrick::HTTPServer.new(BindAddress: ip, Port: 0, RequestTimeout: 4, MaxClients: 16,
                                         Logger: WEBrick::Log.new(File::NULL), AccessLog: [])
        host = "#{ip}:#{server.listeners.first.addr[1]}"
        server.mount_proc('/') do |request, response|
          response['Cache-Control'] = 'no-store'
          response['Referrer-Policy'] = 'no-referrer'
          response['Content-Security-Policy'] = "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'"
          response.status = 404
          next unless request.request_method == 'GET' && request['host'] == host
          if request.path == '/' && request.query['key'] == key
            response.status = 200
            response['Content-Type'] = 'text/html; charset=utf-8'
            response.body = page
          elsif request.path == '/beat' && request['x-visual-key'] == key
            clock = @dj.status
            response.status = 200
            response['Content-Type'] = 'application/json'
            response.body = JSON.generate(connected: clock[:connected], sequence: clock[:sequence],
                                          age: clock[:beatAgeMs], player: clock.dig(:device, :player),
                                          bpm: clock.dig(:device, :bpm))
          end
        end
        @server = server
        @thread = Thread.new { server.start }
        @url = "http://#{host}/?key=#{key}"
        { url: @url }
      end
    end

    def stop
      @lock.synchronize do
        @server&.shutdown
        @thread&.join
        @thread = @server = @url = nil
        { url: nil }
      end
    end
  end

  def self.dmx(channels, address, sequence)
    raise ArgumentError, '512 ganzzahlige Kanalwerte von 0 bis 255 erforderlich.' unless
      channels.is_a?(Array) && channels.length == 512 &&
      channels.all? { |value| value.is_a?(Integer) && value.between?(0, 255) }
    ID + [0x5000].pack('v') + [14].pack('n') +
      [sequence, 0, address & 255, (address >> 8) & 127].pack('C4') +
      [512].pack('n') + channels.pack('C*')
  end

  def self.poll
    ID + [0x2000].pack('v') + [14, 0, 0].pack('nCC')
  end

  def self.subscriber?(packet, address)
    return false unless packet.bytesize >= 194 && packet[0, 8] == ID &&
      packet[8, 2].unpack('v')[0] == 0x2100
    net = packet.getbyte(18) & 127
    subnet = packet.getbyte(19) & 15
    count = [packet[172, 2].unpack('n')[0], 4].min
    count.times.any? do |index|
      output = packet.getbyte(174 + index) & 128 != 0
      artnet = packet.getbyte(182 + index) & 1 == 0
      port_address = (net << 8) | (subnet << 4) | (packet.getbyte(190 + index) & 15)
      output && artnet && port_address == address
    end
  end

  def self.interfaces
    Socket.getifaddrs.each_with_object([]) do |item, result|
      next unless item.addr && item.addr.ipv4?
      result << { name: item.name, ip: item.addr.ip_address }
    end.uniq
  end

  def self.config(input)
    target = IPAddr.new(input.fetch('target'))
    raise ArgumentError, 'Bitte eine IPv4-Unicast-Adresse eingeben.' unless target.ipv4? &&
      target.to_i > 0 && target.to_i < 0xe0000000 && target.to_s != '255.255.255.255'
    fields = [['net', 127], ['subnet', 15], ['universe', 15]].map do |key, max|
      value = input.fetch(key)
      raise ArgumentError, "Ungültiges Feld #{key}." unless value.is_a?(Integer) && value.between?(0, max)
      value
    end
    source = input.fetch('source')
    raise ArgumentError, 'Die gewählte Netzwerkschnittstelle ist nicht verfügbar.' unless
      interfaces.any? { |item| item[:ip] == source }
    { target: target.to_s, source: source, address: (fields[0] << 8) | (fields[1] << 4) | fields[2] }
  end

  class Sender
    ZERO_FRAME = Array.new(512, 0).freeze

    def initialize(ola: nil)
      @lock = Mutex.new
      @ola = ola
      @channels = Array.new(512, 0)
      @pixel_frames = {}
      @blackout = false
      @enabled = false
      @count = 0
      @sequence = 0
      @error = nil
      @last_frame = 0
      @last_reply = 0
      @subscriptions = {}
      @sent_addresses = {}
      @inputs = {}
      @received = 0
      @mapping = ArtNet.mapping(nil)
    end

    def status_unlocked
      if @ola_universe
        return { enabled: @enabled, subscribed: @enabled, packets: @count, received: 0,
                 transport: 'ola', universe: @ola_universe,
                 blackoutPending: !@ola_blackout_pending.nil?, error: @error }
      end

      subscribed = @subscriptions.select { |_, time| now - time < 10 }.keys
      missing = @enabled ? output_addresses - subscribed : []
      { enabled: @enabled, subscribed: @enabled && missing.empty?, packets: @count, received: @received,
        subscribedUniverses: subscribed, missingUniverses: missing.sort, error: @error }
    end

    def status
      @lock.synchronize { status_unlocked }
    end

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def enable(input)
      return enable_ola(input) if input['transport'] == 'ola'

      config = ArtNet.config(input)
      mapping = ArtNet.mapping(input['mapping'])
      @lock.synchronize do
        stop_unlocked
        raise IOError, @error if @ola_blackout_pending

        @ola_universe = nil
        socket = UDPSocket.new
        begin
          socket.bind(config[:source], PORT)
          @socket = socket
          @config = config
          @mapping = mapping
          @inputs = {}
          @subscriptions = {}
          @sent_addresses = {}
          @received = 0
          @channels = Array.new(512, 0)
          @pixel_frames = {}
          @blackout = false
          @enabled = true
          @error = nil
          @last_frame = now
          @last_reply = 0
          @last_poll = 0
          @count = 0
          @sequence = 0
        rescue
          socket.close
          raise
        end
        status_unlocked
      end
    end

    def enable_ola(input)
      raise ArgumentError, 'Lokales DMX über OLA ist auf dem Raspberry Pi verfügbar.' unless @ola

      universe = input.fetch('universe')
      raise ArgumentError, 'Ungültiges OLA-Universum.' unless universe.is_a?(Integer) && universe.between?(0, 65_535)

      mapping = ArtNet.mapping(input['mapping'])
      raise ArgumentError, 'Für lokales DMX bitte Art-Net-Mapping deaktivieren.' if mapping['artnet']['enabled']

      @lock.synchronize do
        @ola.verify_output(universe)
        stop_unlocked
        raise IOError, @error if @ola_blackout_pending

        @ola.write(universe, ZERO_FRAME)
        @ola_universe = universe
        @channels = ZERO_FRAME
        @pixel_frames = {}
        @blackout = false
        @mapping = mapping
        @enabled = true
        @error = nil
        @count = 1
        @last_frame = @last_ola_write = @last_ola_check = now
        @last_ola_channels = ZERO_FRAME
        status_unlocked
      end
    end

    def frame(channels, pixel_frames = {}, blackout: false)
      # Validate before changing the frame buffer.
      raise ArgumentError, 'Ungültiger Blackout-Zustand.' unless blackout == true || blackout == false
      ArtNet.dmx(channels, 0, 1)
      raise ArgumentError, 'Höchstens 32 Pixel-Universen erlaubt.' unless pixel_frames.is_a?(Hash) && pixel_frames.length <= 32
      checked = {}
      pixel_frames.each do |address, values|
        raise ArgumentError, 'Ungültiges Pixel-Universum.' unless address.to_s.match?(/\A\d{1,5}\z/) && address.to_i.between?(0,32767)
        ArtNet.dmx(values, address.to_i, 1)
        raise ArgumentError, 'Doppeltes Pixel-Universum.' if checked.key?(address.to_i)
        checked[address.to_i] = values.dup
      end
      @lock.synchronize do
        if @enabled && @ola_universe
          raise ArgumentError, 'Lokales DMX über OLA unterstützt ein einzelnes Universum ohne Pixelbars.' unless checked.empty?
        elsif @enabled
          reserved = [@config[:address], *(@mapping['artnet']['enabled'] ? @mapping['artnet']['routes'].map { |route| route['targetUniverse'] } : [])]
          raise ArgumentError, 'Pixel-Universen dürfen Hauptausgabe und Art-Net-Mapping nicht überschreiben.' unless (checked.keys & reserved).empty?
          blackout_addresses(@pixel_frames.keys - checked.keys)
        end
        @pixel_frames = checked
        @channels = channels
        @blackout = blackout
        @last_frame = now
        status_unlocked
      end
    end

    def send_frame(channels, address = @config[:address])
      @sequence = (@sequence % 255) + 1
      @socket.send(ArtNet.dmx(channels, address, @sequence), 0, @config[:target], PORT)
      @sent_addresses[address] = true
      @count += 1
    end

    def blackout_addresses(addresses)
      addresses.each do |address|
        next unless subscribed?(address) || @sent_addresses.key?(address)

        begin
          3.times { send_frame(ZERO_FRAME, address) }
          @sent_addresses.delete(address)
        rescue SystemCallError, IOError
          # Retry on the next blackout or stop if this universe previously received output.
        end
      end
    end

    def stop_unlocked
      if @enabled && @ola_universe
        @ola_blackout_pending = @ola_universe
        retry_ola_blackout
      end
      if @enabled && @socket
        blackout_addresses(output_addresses | @sent_addresses.keys)
      end
      @socket.close if @socket && !@socket.closed?
      @socket = nil
      @enabled = false
      @pixel_frames = {}
      @subscriptions.clear
      @sent_addresses.clear
      @last_reply = 0
    end

    def retry_ola_blackout
      @last_ola_blackout_attempt = now
      @ola.write(@ola_blackout_pending, ZERO_FRAME)
      @count += 1
      @ola_blackout_pending = nil
      @error = nil unless @enabled
    rescue IOError => error
      @error = "Ausgabe gestoppt. OLA-Blackout noch nicht bestätigt: #{error.message}"
    end

    def stop
      @lock.synchronize { stop_unlocked; status_unlocked }
    end

    def output_addresses
      [@config[:address], *@pixel_frames.keys, *(@mapping['artnet']['enabled'] ? @mapping['artnet']['routes'].map { |route| route['targetUniverse'] } : [])].uniq
    end

    def subscribed?(address)
      @subscriptions.key?(address) && now - @subscriptions[address] < 10
    end

    def set_mapping(input)
      mapping = ArtNet.mapping(input)
      @lock.synchronize do
        if @enabled && @ola_universe
          raise ArgumentError, 'Für lokales DMX bitte Art-Net-Mapping deaktivieren.' if mapping['artnet']['enabled']

          @mapping = mapping
          return status_unlocked
        end
        raise ArgumentError, 'Art-Net-Mapping kollidiert mit Pixel-Universen.' if mapping['artnet']['enabled'] && mapping['artnet']['routes'].any? { |route| @pixel_frames.key?(route['targetUniverse']) }
        old_addresses = @enabled ? output_addresses : []
        if @enabled
          new_addresses = [@config[:address], *@pixel_frames.keys, *(mapping['artnet']['enabled'] ? mapping['artnet']['routes'].map { |route| route['targetUniverse'] } : [])].uniq
          blackout_addresses(old_addresses - new_addresses)
        end
        @mapping = mapping
        @inputs.clear
        status_unlocked
      end
    end

    def receive_packet(packet, peer)
      ip = peer[3]
      if packet.bytesize >= 10 && packet[0, 8] == ID && packet[8, 2].unpack('v')[0] == 0x2100
        return unless ip == @config[:target]
        ArtNet.subscriptions(packet).each { |address| @subscriptions[address] = now }
        @last_reply = now if output_addresses.any? { |address| subscribed?(address) }
        return
      end
      return unless @mapping['artnet']['enabled'] && ip != @config[:source]
      incoming = ArtNet.read_dmx(packet)
      return unless incoming
      return unless @mapping['artnet']['routes'].any? do |route|
        route['sourceUniverse'] == incoming[:address] && (route['sourceIP'].empty? || route['sourceIP'] == ip)
      end
      key = [ip, incoming[:address]]
      old = @inputs[key]
      if old && now - old[:time] < 2.5 && incoming[:sequence] != 0 && old[:sequence] != 0
        distance = (incoming[:sequence] - old[:sequence]) & 255
        return unless distance.between?(1, 127)
      end
      @inputs[key] = incoming.merge(time: now)
      @received += 1
    end

    def mapped_frames
      if @blackout
        return output_addresses.each_with_object({}) { |address, frames| frames[address] = Array.new(512, 0) }
      end

      frames = { @config[:address] => ArtNet.remap_dmx(@channels, @mapping) }.merge(@pixel_frames)
      return frames unless @mapping['artnet']['enabled']
      @mapping['artnet']['routes'].each do |route|
        destination = (frames[route['targetUniverse']] ||= Array.new(512, 0))
        # The newest eligible sender wins each explicitly mapped range.
        candidates = @inputs.select do |(ip, address), record|
          address == route['sourceUniverse'] && (route['sourceIP'].empty? || route['sourceIP'] == ip) && now - record[:time] < 2.5
        end
        source = candidates.values.max_by { |record| record[:time] }
        values = source ? source[:channels][route['sourceChannel'] - 1, route['count']] : Array.new(route['count'], 0)
        destination[route['targetChannel'] - 1, route['count']] = values
      end
      frames
    end

    def tick
      @lock.synchronize do
        if @ola_blackout_pending && now - @last_ola_blackout_attempt >= 1
          retry_ola_blackout
        end
        return unless @enabled
        if now - @last_frame > 3
          stop_unlocked
          @error ||= 'Die Bedienoberfläche antwortet nicht. Ausgabe gestoppt.'
          return
        end
        return tick_ola if @ola_universe
        if now - @last_poll >= 2.5
          @socket.send(ArtNet.poll, 0, @config[:target], PORT)
          @last_poll = now
        end
        20.times do
          incoming = @socket.recvfrom_nonblock(4096, exception: false)
          break if incoming == :wait_readable
          packet, peer = incoming
          receive_packet(packet, peer)
        end
        frames = mapped_frames
        if @blackout
          # Give previously used universes a final zero frame burst even if discovery has expired.
          blackout_addresses(frames.keys.reject { |address| subscribed?(address) })
        end
        frames.each { |address, frame| send_frame(frame, address) if subscribed?(address) }
      rescue SystemCallError, IOError => error
        stop_unlocked
        @error = "Art-Net-Verbindung unterbrochen: #{error.message}"
      end
    end

    def tick_ola
      if now - @last_ola_check >= 1
        @ola.verify_output(@ola_universe)
        @last_ola_check = now
      end
      channels = @blackout ? ZERO_FRAME : ArtNet.remap_dmx(@channels, @mapping)
      return if channels == @last_ola_channels && now - @last_ola_write < 0.5

      @ola.write(@ola_universe, channels)
      @last_ola_channels = channels
      @last_ola_write = now
      @count += 1
    rescue IOError => error
      stop_unlocked
      @error ||= "OLA-Ausgabe gestoppt: #{error.message}"
    end
  end

  # Commands are acknowledged by the active UI, never reported as executed on enqueue.
  class RemoteControl
    EDIT_ACTIONS = %w[add_fixture save_scene set_step].freeze
    ACTIONS = (%w[play_scene blackout stop set_master get_scene] + EDIT_ACTIONS).freeze

    def initialize
      @lock = Mutex.new
      @changed = ConditionVariable.new
      @queue = []
      @results = {}
      @state = nil
      @last = 0
    end

    def now
      Process.clock_gettime(Process::CLOCK_MONOTONIC)
    end

    def status
      @lock.synchronize { { connected: now - @last < 2, ui: @state } }
    end

    def poll(input, output_enabled: false)
      @lock.synchronize do
        state = input.fetch('state')
        raise ArgumentError, 'Ungültiger Bedienstatus.' unless state.is_a?(Hash)
        @state = state
        @last = now
        ack = input['ack']
        if ack.is_a?(Hash) && @results.key?(ack['id'])
          @results[ack['id']] = ack
          @changed.broadcast
        end
        command = @queue.shift
        if command && output_enabled && EDIT_ACTIONS.include?(command[:action])
          @results[command[:id]] = { id: command[:id], error: 'Bitte vor der MCP-Programmierung die DMX-Ausgabe stoppen.' }
          @changed.broadcast
          command = nil
        end
        { command: command }
      end
    end

    def command(input, output_enabled: false)
      action = input.fetch('action')
      args = input.fetch('args', {})
      raise ArgumentError, 'Unbekannter Steuerbefehl.' unless ACTIONS.include?(action) && args.is_a?(Hash)
      if EDIT_ACTIONS.include?(action) && output_enabled
        raise ArgumentError, 'Bitte vor der MCP-Programmierung die DMX-Ausgabe stoppen.'
      end
      if %w[play_scene get_scene set_step].include?(action)
        raise ArgumentError, 'Szenen-ID fehlt.' unless args['sceneId'].is_a?(String) && args['sceneId'].match?(/\A[-a-zA-Z0-9]+\z/)
      elsif action == 'set_master'
        raise ArgumentError, 'Helligkeit muss zwischen 0 und 100 liegen.' unless args['level'].is_a?(Numeric) && args['level'].between?(0, 100)
      end
      @lock.synchronize do
        raise ArgumentError, 'Keine aktive Bedienoberfläche.' unless now - @last < 2
        raise ArgumentError, 'MCP-Fernsteuerung in Verbindung aktivieren.' unless @state && @state['remoteEnabled'] == true
        raise ArgumentError, 'Zu viele ausstehende Befehle.' if @results.length >= 8
        id = SecureRandom.hex(12)
        @results[id] = nil
        @queue << { id: id, action: action, args: args }
        deadline = now + 4
        begin
          while !@results[id] && now < deadline
            @changed.wait(@lock, deadline - now)
          end
          raise ArgumentError, 'Keine Ausführungsbestätigung von der Bedienoberfläche.' unless @results[id]
          @results[id]
        ensure
          @results.delete(id)
          @queue.reject! { |item| item[:id] == id }
        end
      end
    end
  end

  def self.run(page_path, bind: '127.0.0.1', port: 49365, token: SecureRandom.hex(32), platform: 'mac', ola: nil)
    sender = Sender.new(ola: ola)
    dj = DJLink.new
    visuals = VisualServer.new(page_path, dj)
    control = RemoteControl.new
    scene_ai = NullLightSceneAI.new
    bundle_resources = ENV['NULLLIGHT_BUNDLE_RESOURCES'] || File.dirname(page_path)
    begin
      updates = platform == 'mac' ? NullLightUpdater.new(bundle_resources, cache: ENV['NULLLIGHT_UPDATE_CACHE_DIR']) : nil
    rescue StandardError
      updates = nil
    end
    begin
      running_version = JSON.parse(File.read(File.join(File.dirname(page_path), 'version.json'))).fetch('version')
    rescue StandardError
      running_version = JSON.parse(File.read(File.expand_path('../version.json', File.dirname(page_path)))).fetch('version') rescue 0
    end
    update_status = lambda do
      info = updates ? updates.status : { 'state' => 'unavailable', 'message' => 'Update-Quelle nicht erreichbar.' }
      if ENV['NULLLIGHT_UPDATE_FAILED'] == '1'
        info = info.merge('state' => 'error', 'message' => 'Das Update konnte nicht starten. Die mitgelieferte Version wurde gestartet.')
      end
      info.merge('runningVersion' => running_version)
    end
    server = WEBrick::HTTPServer.new(
      BindAddress: bind, Port: port,
      Logger: WEBrick::Log.new(File::NULL), AccessLog: [],
      RequestTimeout: 5, MaxClients: 8
    )
    origin = "http://#{bind == '0.0.0.0' ? '127.0.0.1' : bind}:#{port}"
    hosts = ['127.0.0.1', 'localhost', Socket.gethostname, Socket.gethostname + '.local', *interfaces.map { |item| item[:ip] }].map { |host| "#{host}:#{port}" }
    server.mount_proc('/') do |request, response|
      response['Cache-Control'] = 'no-store'
      response['X-Content-Type-Options'] = 'nosniff'
      response['Referrer-Policy'] = 'no-referrer'
      response['Content-Type'] = 'application/json; charset=utf-8'
      begin
        raise ArgumentError, 'Zugriff abgelehnt.' unless hosts.include?(request['host'])
        if request.path == '/' && request.request_method == 'GET' && request.query['session'] == token
          response['Content-Type'] = 'text/html; charset=utf-8'
          response['Content-Security-Policy'] = "default-src 'self'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; img-src 'self' blob: data:; frame-ancestors 'none'"
          response.body = File.read(page_path, encoding: 'UTF-8').sub('/* NATIVE_SESSION */', "window.lichtpultSession = #{JSON.generate(token)}; window.lichtpultPlatform = #{JSON.generate(platform)};")
          next
        end
        raise ArgumentError, 'Zugriff abgelehnt.' unless request['x-lichtpult-session'] == token
        raise ArgumentError, 'Fremder Ursprung.' if request['origin'] && request['origin'] != "http://#{request['host']}"
        if request.path == '/api/ai/status' && request.request_method == 'GET'
          response.body = JSON.generate(scene_ai.status)
          next
        end
        if request.path == '/api/update/status' && request.request_method == 'GET'
          response.body = JSON.generate(update_status.call)
          next
        end
        if request.path == '/api/dj/status' && request.request_method == 'GET'
          response.body = JSON.generate(dj.status)
          next
        end
        if request.path == '/api/control/status' && request.request_method == 'GET'
          response.body = JSON.generate(control.status.merge(output: sender.status, dj: dj.status))
          next
        end
        if request.path == '/api/status' && request.request_method == 'GET'
          response.body = JSON.generate(sender.status.merge(interfaces: interfaces, platform: platform, dj: dj.status, visuals: visuals.status, update: update_status.call))
          next
        end
        limit = case request.path
                when '/api/control/poll', '/api/frame' then 262_144
                when '/api/control' then 65_536
                else 16_384
                end
        raise ArgumentError, 'Ungültige Anfrage.' unless request.request_method == 'POST' &&
          request['content-type'].to_s.start_with?('application/json') &&
          request.body.to_s.bytesize <= limit
        input = JSON.parse(request.body)
        raise ArgumentError, 'JSON-Objekt erforderlich.' unless input.is_a?(Hash)
        result = case request.path
                 when '/api/enable' then sender.enable(input)
                 when '/api/frame' then sender.frame(input.fetch('channels'), input.fetch('pixelFrames', {}), blackout: input.fetch('blackout', false))
                 when '/api/stop' then sender.stop
                 when '/api/mapping' then sender.set_mapping(input.fetch('mapping'))
                 when '/api/dj/enable' then dj.enable(input)
                 when '/api/dj/stop' then dj.stop
                 when '/api/visuals/start' then visuals.start(input.fetch('ip'))
                 when '/api/visuals/stop' then visuals.stop
                 when '/api/control/poll' then control.poll(input, output_enabled: sender.status[:enabled])
                 when '/api/control' then control.command(input, output_enabled: sender.status[:enabled])
                 when '/api/ai/config'
                   raise ArgumentError, 'API-Schlüssel nur direkt am lokalen Rechner eingeben; auf dem Pi OPENAI_API_KEY verwenden.' unless %w[127.0.0.1 ::1].include?(request.peeraddr[3])
                   scene_ai.configure(input)
                 when '/api/ai/generate' then scene_ai.generate(input)
                 when '/api/update/start'
                   updates.start_install if updates
                   update_status.call
                 when '/api/update/cancel'
                   updates.cancel_install if updates
                   update_status.call
                 when '/api/update/install'
                   updates.install if updates
                   update_status.call
                 when '/api/update/check'
                   updates.check if updates
                   update_status.call
                 else raise ArgumentError, 'Unbekannte Funktion.'
                 end
        response.body = JSON.generate(result)
      rescue ArgumentError, KeyError, JSON::ParserError, IPAddr::InvalidAddressError, SystemCallError, IOError => error
        response.status = 400
        response.body = JSON.generate(error: error.message)
      end
    end
    parent_pid = Process.ppid
    running = true
    worker = Thread.new do
      while running
        begin
          Process.kill(0, parent_pid)
        rescue Errno::ESRCH
          server.shutdown
          break
        end
        sender.tick
        sleep(1.0 / 30)
      end
    end
    beat_worker = Thread.new do
      while running
        sleep(dj.tick ? 0.005 : 0.1)
      end
    end
    %w[TERM INT].each { |signal| trap(signal) { server.shutdown } }
    puts "#{origin}/?session=#{token}"
    STDOUT.flush
    begin
      server.start
    ensure
      running = false
      worker.join
      beat_worker.join
      visuals.stop
      sender.stop
      dj.stop
    end
  end
end

ArtNet.run(ARGV.fetch(0)) if $PROGRAM_NAME == __FILE__

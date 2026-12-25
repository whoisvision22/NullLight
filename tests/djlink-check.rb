# frozen_string_literal: true
require_relative '../native/macos/artnet'

def assert(condition, message)
  raise message unless condition
end

def beat_packet(player: 1, beat: 1, bpm: 12_800, pitch: 0x100000)
  packet = "\0".b * 96
  packet[0, 10] = 'Qspt1WmJOL'
  packet.setbyte(10, 0x28)
  packet[11, 8] = 'CDJ-3000'
  packet.setbyte(33, player)
  packet[34, 2] = [60].pack('n')
  packet[84, 4] = [pitch].pack('N')
  packet[90, 2] = [bpm].pack('n')
  packet.setbyte(92, beat)
  packet
end

value = ArtNet::DJLink.parse(beat_packet(pitch: 0x108000, beat: 4))
assert(value[:bpm] == 132.0 && value[:beat] == 4 && value[:name] == 'CDJ-3000', 'Pitch / BPM / Beat falsch.')
assert(ArtNet::DJLink.parse(beat_packet(player: 6)), 'Player 6 fehlt.')
[beat_packet[0, 95], beat_packet + "\0", beat_packet(player: 33), beat_packet(beat: 0),
 beat_packet(bpm: 65_535), beat_packet(pitch: 0), beat_packet(pitch: 0x300000), 'x' * 96].each do |packet|
  assert(ArtNet::DJLink.parse(packet).nil?, 'Ungültiges Beat-Paket akzeptiert.')
end
wrong = beat_packet.dup; wrong.setbyte(10, 3)
assert(ArtNet::DJLink.parse(wrong).nil?, 'Falscher Pakettyp akzeptiert.')

# Real UDP loopback exercises receive, source locking, duplicates and timeout.
clock = 10.0
listener = ArtNet::DJLink.new
listener.define_singleton_method(:now) { clock }
socket = UDPSocket.new
begin
  listener.enable('player' => 1)
  send_beat = lambda do |player, beat|
    socket.send(beat_packet(player: player, beat: beat), 0, '127.0.0.1', 50_001)
    IO.select([listener.instance_variable_get(:@socket)], nil, nil, 1)
    listener.tick
  end
  send_beat.call(2, 1)
  assert(!listener.status[:connected], 'Falscher Player wurde gewählt.')
  send_beat.call(1, 1)
  assert(listener.status[:connected] && listener.status[:sequence] == 1, 'UDP-Beat fehlt.')
  send_beat.call(1, 1)
  assert(listener.status[:sequence] == 1, 'Doppelter Beat übernommen.')
  clock += 0.5
  send_beat.call(1, 2)
  assert(listener.status[:sequence] == 2, 'Nächster Beat fehlt.')
  clock += 3.1
  assert(!listener.status[:connected], 'Verlust muss nach 3 Sekunden gemeldet werden.')
  listener.stop
  assert(!listener.status[:enabled], 'Socket nicht geschlossen.')
  listener.enable('player' => 0)
  send_beat.call(2, 1)
  clock += 0.5
  send_beat.call(1, 2)
  assert(listener.status[:device][:player] == 2, 'Automatik mischt Player.')
  clock += 3.1
  send_beat.call(1, 3)
  assert(listener.status[:device][:player] == 1, 'Neuer Player nach Timeout fehlt.')
ensure
  listener.stop
  socket.close
end
puts 'Passed: CDJ-3000 beat parsing, pitch, invalid packets, UDP, player selection, source lock, duplicate rejection and signal loss.'

# Four simultaneous decks on an isolated synthetic LAN. No live broadcasts.
def status_packet(player, master, handoff = 255)
  packet = "\0".b * 284
  packet[0, 10] = ArtNet::DJLink::MAGIC
  packet.setbyte(10, 10)
  packet[34, 2] = [248].pack('n')
  packet.setbyte(33, player)
  packet.setbyte(36, player)
  packet.setbyte(0x89, master ? 0x60 : 0x40)
  packet.setbyte(0x9f, handoff)
  packet.setbyte(0x28, 1)
  packet.setbyte(0x29, 3)
  packet[0x2c, 4] = [669].pack('N')
  packet[0x8c, 4] = [0x100000].pack('N')
  packet[0x92, 2] = [15_200].pack('n')
  packet[0xa0, 4] = [140].pack('N')
  packet
end

clock = 0.0
listener = ArtNet::DJLink.new
listener.define_singleton_method(:now) { clock }
begin
  listener.enable('player' => 'master')
  link = listener.instance_variable_get(:@link)
  lan = { ip: '192.0.2.20', subnet: IPAddr.new('192.0.2.0/24'), mac: 'abcdef' }
  link.instance_variable_set(:@lan, lan)
  link.instance_variable_set(:@next_announce, 20)
  link.instance_variable_set(:@number, 7)
  ip = ->(id) { "192.0.2.#{id}" }
  (1..4).each do |id|
    hello = link.class.announcement(lan.merge(ip: ip.call(id)), id)
    hello[12, 8] = 'CDJ-2000'
    link.discover(hello, ip.call(id), clock)
  end
  report = ->(id, master, handoff = 255) { link.report(status_packet(id, master, handoff), ip.call(id), clock) }
  pulse = ->(id) { listener.receive(beat_packet(player: id, bpm: 15_200), ip.call(id), clock) }
  previous = nil
  [3, 1, 4, 2].each_with_index do |master, index|
    clock += 0.4
    pulse.call(master) if previous
    report.call(previous, true, master) if previous
    (1..4).each { |id| report.call(id, id == master) }
    (1..4).each { |id| pulse.call(id) }
    state = listener.status
    assert(state[:sequence] == index + 1 && state[:device][:player] == master, 'Masterwechsel / doppelte Beats.')
    assert(state[:decks].length == 4 && state[:decks].first.values_at(:trackId, :trackBeat, :bpm) == [669, 140, 152], 'Deck-Metadaten fehlen.')
    previous = master
  end
  clock += 0.4
  listener.receive(beat_packet(player: 2), ip.call(4))
  link.report(status_packet(3, true), ip.call(4), clock)
  link.report(status_packet(3, true)[0, 100], ip.call(3), clock)
  assert(listener.status[:sequence] == 4 && link.source.last == 2, 'Falsche IP oder Länge zugelassen.')
  report.call(2, false)
  pulse.call(1)
  clock += 0.05
  # The next status is received in the same tick as a cached beat.
  socket = link.instance_variable_get(:@status)
  queue = [[status_packet(1, true), [nil, nil, nil, ip.call(1)]]]
  socket.define_singleton_method(:recvfrom_nonblock) { |*args, **opts| queue.shift || :wait_readable }
  listener.tick
  assert(listener.status[:sequence] == 5 && listener.status[:device][:player] == 1, 'Beat vor Status verloren.')
  clock += 3.2
  listener.tick
  assert(!listener.status[:connected] && !link.source && link.decks.empty?, 'Veraltete Decks aktiv.')
ensure
  listener.stop
end
puts 'Passed: four decks, tempo-master handoff, metadata, early beats, stale and invalid status.'

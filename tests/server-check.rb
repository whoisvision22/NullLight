# frozen_string_literal: true
require 'net/http'
require 'tmpdir'
require 'open3'
require 'timeout'
require 'rbconfig'
require_relative '../native/macos/artnet'

def assert(condition, message)
  raise message unless condition
end

# Full Pi HTTP process: private page, authenticated API, CDJ and MCP UI bridge.
Dir.mktmpdir('nulllight-pi-check-') do |state|
  port_socket = TCPServer.new('127.0.0.1', 0)
  port = port_socket.addr[1]
  port_socket.close
  ola_frames = Queue.new
  ola_patched = false
  ola_online = true
  ola_server = WEBrick::HTTPServer.new(BindAddress: '127.0.0.1', Port: 0,
                                       Logger: WEBrick::Log.new(File::NULL), AccessLog: [])
  ola_server.mount_proc('/json/universe_info') do |request, response|
    assert(request.query['id'] == '1', 'Falsches OLA-Universum abgefragt.')
    response.body = JSON.generate(id: 1, input_ports: [], output_ports: ola_patched ? [{ id: '1-O-0' }] : [])
  end
  ola_server.mount_proc('/set_dmx') do |request, response|
    assert(request.request_method == 'POST' && request.query['u'] == '1', 'Ungültige OLA-Anfrage.')
    if ola_online
      ola_frames << request.query.fetch('d').split(',').map(&:to_i)
      response.body = 'ok'
    else
      response.status = 503
    end
  end
  ola_thread = Thread.new { ola_server.start }
  env = { 'NULLLIGHT_STATE_DIR' => state, 'NULLLIGHT_PORT' => port.to_s, 'NULLLIGHT_BIND' => '127.0.0.1',
          'NULLLIGHT_OLA_PORT' => ola_server.listeners.first.addr[1].to_s }
  stdin, stdout, stderr, process = Open3.popen3(env, RbConfig.ruby, 'native/raspberrypi/server.rb')
  begin
    url = Timeout.timeout(10) { stdout.gets }
    assert(url && url.include?('?session='), 'Start-URL fehlt.')
    uri = URI(url.strip)
    token = File.read(File.join(state, 'session.key')).strip
    request = lambda do |path, body = nil, authenticated = true, extra = {}|
      target = URI("http://127.0.0.1:#{port}#{path}")
      req = body ? Net::HTTP::Post.new(target) : Net::HTTP::Get.new(target)
      req['X-Lichtpult-Session'] = token if authenticated
      req['Content-Type'] = 'application/json'
      extra.each { |key, value| req[key] = value }
      req.body = JSON.generate(body) if body
      Net::HTTP.start(target.host, target.port, nil, nil, nil, nil, read_timeout: 7) { |http| http.request(req) }
    end
    assert(request.call('/', nil, false).code == '400', 'Seite ohne Schlüssel zugänglich.')
    page = request.call(uri.request_uri, nil, false)
    assert(page.code == '200' && page.body.include?('lichtpultPlatform = "raspberrypi"'), 'Pi-Seite fehlt.')
    assert(page['content-security-policy'].include?("frame-ancestors 'none'"), 'CSP fehlt.')
    assert(request.call('/api/status', nil, false).code == '400', 'API ohne Schlüssel zugänglich.')
    assert(request.call('/api/status', nil, true, 'Host' => 'attacker.example').code == '400', 'Fremder Host akzeptiert.')
    assert(request.call('/api/stop', {}, true, 'Origin' => 'http://attacker.example').code == '400', 'Fremder Ursprung akzeptiert.')
    status = JSON.parse(request.call('/api/status').body)
    assert(status['platform'] == 'raspberrypi' && status['interfaces'].any?, 'Schnittstellen fehlen.')
    assert(status['update']['runningVersion'] == JSON.parse(File.read('version.json'))['version'], 'Pi-Version falsch.')
    assert(request.call('/api/dj/enable', { player: 1 }).code == '200', 'CDJ-Empfang startet nicht.')
    assert(JSON.parse(request.call('/api/dj/status').body)['enabled'], 'CDJ-Status falsch.')
    request.call('/api/dj/stop', {})
    assert(request.call('/api/visuals/start', { ip: '0.0.0.0' }).code == '400', 'Wildcard freigegeben.')
    visual = URI(JSON.parse(request.call('/api/visuals/start', { ip: '127.0.0.1' }).body).fetch('url'))
    key = URI.decode_www_form(visual.query).to_h.fetch('key')
    Net::HTTP.start(visual.host, visual.port, nil) do |client|
      viewer = client.get(visual.request_uri)
      assert(viewer.code == '200' && viewer.body.include?('BOUNCE') && !viewer.body.include?(token), 'Beamer-Seite fehlt.')
      assert(client.get('/').code == '404' && client.get('/beat').code == '404', 'Beamer ohne Schlüssel erreichbar.')
      headers = { 'X-Visual-Key' => key }
      assert(client.get('/api/status', headers).code == '404', 'Steuerung im Beamer erreichbar.')
      clock = JSON.parse(client.get('/beat', headers).body)
      assert(clock.keys.sort == %w[age bpm connected player sequence], 'Beamer-Datenumfang falsch.')
    end
    assert(request.call('/api/visuals/stop', {}).code == '200', 'Beamer stoppt nicht.')
    assert(request.call('/api/control', { action: 'blackout' }).code == '400', 'MCP ohne Browser akzeptiert.')
    request.call('/api/control/poll', { state: { remoteEnabled: false } })
    assert(request.call('/api/control', { action: 'blackout' }).code == '400', 'MCP ohne Freigabe akzeptiert.')
    request.call('/api/control/poll', { state: { remoteEnabled: true } })
    command = Thread.new { request.call('/api/control', { action: 'set_master', args: { level: 25 } }) }
    incoming = nil
    Timeout.timeout(2) do
      until incoming
        incoming = JSON.parse(request.call('/api/control/poll', { state: { remoteEnabled: true } }).body)['command']
        sleep(0.01) unless incoming
      end
    end
    assert(incoming['action'] == 'set_master', 'MCP-Befehl fehlt in UI-Poll.')
    assert(command.alive?, 'MCP meldet Erfolg vor UI-Bestätigung.')
    request.call('/api/control/poll', { state: { remoteEnabled: true, master: 25 }, ack: { id: incoming['id'], result: { master: 25 } } })
    result = JSON.parse(command.value.body)
    assert(result['result']['master'] == 25, 'MCP-Ausführungsbestätigung fehlt.')
    assert(request.call('/api/control', { action: 'set_master', args: { level: 101 } }).code == '400', 'Ungültiger Master akzeptiert.')
    expired = request.call('/api/control', { action: 'blackout' })
    assert(expired.code == '400' && JSON.parse(expired.body)['error'].include?('Ausführungsbestätigung'), 'Nicht bestätigter Befehl als erfolgreich gemeldet.')
    poll = JSON.parse(request.call('/api/control/poll', { state: { remoteEnabled: true } }).body)
    assert(poll['command'].nil?, 'Abgelaufener Befehl darf nicht später ausgeführt werden.')
    assert(request.call('/api/ai/status').code == '200', 'KI-Status fehlt.')
    assert(request.call('/api/ai/status',nil,false).code == '400', 'KI-Status ohne Sitzung erreichbar.')
    assert(request.call('/api/ai/generate',{'prompt'=>'Test','fixtures'=>[]}).code == '400','Ungültiger KI-Kontext akzeptiert.')
    assert(request.call('/api/frame',{'channels'=>Array.new(512,0),'pixelFrames'=>{'1'=>Array.new(512,10)}}).code == '200','Pixel-Frames werden nicht angenommen.')
    assert(request.call('/api/frame',{'channels'=>Array.new(512,0),'blackout'=>true}).code == '200','Blackout-Flag wird nicht angenommen.')
    assert(request.call('/api/frame',{'channels'=>Array.new(512,0),'blackout'=>'true'}).code == '400','Ungültiges Blackout-Flag wird angenommen.')

    ola_config = { transport: 'ola', universe: 1 }
    assert(request.call('/api/enable', ola_config).code == '400', 'OLA-Ausgabe ohne zugeordneten Port gestartet.')
    ola_patched = true
    ola_frame = lambda { |expected| Timeout.timeout(5) { loop { break if ola_frames.pop == expected } } }
    zero = Array.new(512, 0)
    colors = [11, 22, 33, 44] + Array.new(508, 0)
    enabled = JSON.parse(request.call('/api/enable', ola_config).body)
    assert(enabled['enabled'] && enabled['transport'] == 'ola' && enabled['universe'] == 1, 'OLA-Ausgabestatus falsch.')
    locked = request.call('/api/control', { action: 'save_scene', args: { name: 'Test' } })
    assert(locked.code == '400' && JSON.parse(locked.body)['error'].include?('DMX-Ausgabe stoppen'), 'MCP-Programmierung bei laufender Ausgabe zugelassen.')
    ola_frame.call(zero)
    assert(request.call('/api/frame', { channels: colors, pixelFrames: { '1' => zero } }).code == '400',
           'OLA hat zusätzliche Pixel-Universen angenommen.')
    assert(request.call('/api/frame', { channels: colors }).code == '200', 'RGBW-Frame abgelehnt.')
    ola_frame.call(colors)
    assert(request.call('/api/frame', { channels: colors, blackout: true }).code == '200', 'OLA-Blackout abgelehnt.')
    ola_frame.call(zero)
    request.call('/api/frame', { channels: colors })
    ola_frame.call(colors)

    ola_online = false
    stopped = JSON.parse(request.call('/api/stop', {}).body)
    assert(!stopped['enabled'] && stopped['blackoutPending'] && stopped['error'], 'Fehler beim Stop-Blackout fehlt.')
    ola_online = true
    ola_frame.call(zero)
    assert(!JSON.parse(request.call('/api/status').body)['blackoutPending'], 'Blackout-Wiederholung nicht bestätigt.')

    assert(request.call('/api/enable', ola_config).code == '200', 'OLA-Ausgabe lässt sich nicht erneut starten.')
    ola_frame.call(zero)
    request.call('/api/frame', { channels: colors })
    ola_frame.call(colors)
    ola_frame.call(zero)
    assert(!JSON.parse(request.call('/api/status').body)['enabled'], 'OLA-Watchdog hat die Ausgabe nicht gestoppt.')
    puts 'Passed: Pi server and OLA loopback, RGBW, full-frame blackout, stop recovery, watchdog and MCP bridge.'
  ensure
    Process.kill(Gem.win_platform? ? 'KILL' : 'TERM', process.pid) if process.alive?
    process.join(5)
    Process.kill('KILL', process.pid) if process.alive?
    [stdin, stdout, stderr].each(&:close)
    ola_server.shutdown
    ola_thread.join
  end
end

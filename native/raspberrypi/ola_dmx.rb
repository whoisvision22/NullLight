# frozen_string_literal: true

require 'json'
require 'net/http'

class OlaDmx
  def initialize(port: 9090)
    raise ArgumentError, 'Ungültiger OLA-Port.' unless port.between?(1, 65_535)

    @port = port
  end

  def verify_output(universe)
    request = Net::HTTP::Get.new("/json/universe_info?id=#{universe}")
    info = JSON.parse(exchange(request))
    unless info.is_a?(Hash) && info['id'] == universe && info['output_ports'].is_a?(Array) &&
           info['output_ports'].size == 1 && info['input_ports'] == []
      raise IOError, "In OLA Universum #{universe} genau einen DMX-Ausgang und keine Eingänge zuordnen."
    end
  rescue JSON::ParserError
    raise IOError, "OLA-Universum #{universe} fehlt. Zuerst in OLA dem HAT oder USB-Adapter zuordnen."
  end

  def write(universe, channels)
    request = Net::HTTP::Post.new('/set_dmx')
    request.set_form_data('u' => universe, 'd' => channels.join(','))
    raise IOError, 'OLA hat den DMX-Frame abgelehnt.' unless exchange(request).strip == 'ok'
  end

  private

  def exchange(request)
    http = Net::HTTP.new('127.0.0.1', @port, nil)
    http.open_timeout = http.read_timeout = http.write_timeout = 0.3
    http.max_retries = 0
    response = http.start { |connection| connection.request(request) }
    return response.body.to_s if response.is_a?(Net::HTTPSuccess)

    raise IOError, "OLA-Anfrage fehlgeschlagen (HTTP #{response.code}). Universum und DMX-Ausgang in OLA prüfen."
  rescue SystemCallError, Timeout::Error, EOFError, Net::HTTPBadResponse
    raise IOError, "OLA antwortet nicht auf 127.0.0.1:#{@port}. Läuft olad auf dem Pi?"
  end
end

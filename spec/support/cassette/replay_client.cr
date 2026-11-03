require "../../../src/crig"
require "./recording"

module Crig
  module Cassette
    # The replaying HTTP client (upstream `rig-cassette`'s replay proxy, the
    # transport half): it answers a request from a `Recording` instead of a
    # socket, and hands the reply back in the shape `Driver::HttpTransport`
    # already knows — so framing, status handling, the request-id header and
    # every decoder stay on the production path.
    class ReplayClient
      include Crig::HttpClient::HttpClientExt

      getter recording : Recording

      def initialize(@recording : Recording)
      end

      def send(
        req : HTTP::Request,
        body : Bytes = Bytes.empty,
      ) : Crig::HttpClient::Result(Crig::HttpClient::Response(Crig::HttpClient::LazyBytes), Crig::HttpClient::Error)
        interaction = consume(req, body)
        channel = Channel(Crig::HttpClient::Result(Bytes, Crig::HttpClient::Error)).new(1)
        channel.send(Crig::HttpClient::Result(Bytes, Crig::HttpClient::Error).ok(interaction.response.body.to_slice))
        channel.close

        Crig::HttpClient::Result(Crig::HttpClient::Response(Crig::HttpClient::LazyBytes), Crig::HttpClient::Error).ok(
          Crig::HttpClient::Response(Crig::HttpClient::LazyBytes).new(
            Crig::HttpClient::LazyBytes.new(channel),
            status_code: interaction.response.status,
            headers: headers(interaction),
          )
        )
      end

      def send_multipart(
        req : HTTP::Request,
        form : Crig::HttpClient::MultipartForm,
      ) : Crig::HttpClient::Result(Crig::HttpClient::Response(Crig::HttpClient::LazyBytes), Crig::HttpClient::Error)
        # The recordings carry multipart bodies only for the media endpoints;
        # the operations ported so far send JSON, so a multipart request is a
        # cell the harness does not cover yet rather than a silent mismatch.
        raise UnmatchedRequest.new(
          "#{@recording.name}: multipart requests are not replayed yet (#{req.method} #{req.resource})"
        )
      end

      def send_streaming(
        req : HTTP::Request,
        body : Bytes = Bytes.empty,
      ) : Crig::HttpClient::Result(Crig::HttpClient::StreamingResponse, Crig::HttpClient::Error)
        interaction = consume(req, body)
        channel = Channel(Crig::HttpClient::Result(Bytes, Crig::HttpClient::Error)).new(1)
        channel.send(Crig::HttpClient::Result(Bytes, Crig::HttpClient::Error).ok(interaction.response.body.to_slice))
        channel.close

        Crig::HttpClient::Result(Crig::HttpClient::StreamingResponse, Crig::HttpClient::Error).ok(
          Crig::HttpClient::StreamingResponse.new(
            channel,
            status_code: interaction.response.status,
            headers: headers(interaction),
          )
        )
      end

      private def consume(request : HTTP::Request, body : Bytes) : Interaction
        text =
          if body.empty?
            nil
          else
            String.new(body)
          end
        @recording.consume(request.method, request.resource, request.headers, text)
      end

      private def headers(interaction : Interaction) : HTTP::Headers
        headers = HTTP::Headers.new
        interaction.response.headers.each { |name, value| headers[name] = value }
        headers
      end
    end
  end
end

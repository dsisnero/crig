require "../../decision/source"
require "../../driver/http_transport"
require "../../driver/model"
require "../../http_client"
require "./evaluate"
require "./jev_config"

module Crig
  module Providers
    module Typesafeai
      # The bundled transport a client built from a configuration sends
      # through (upstream's shared `reqwest` client, which a configuration
      # with no transport named supplies).
      alias DefaultTransport = Crig::Driver::HttpTransport(Crig::HttpClient::Native)

      # Jev: its configuration on a transport (upstream `Jev`, #2550). The
      # model it builds sends through that transport, and the client itself is
      # a `Crig::Decision::Source`, so a Jev caller and a local decision source
      # are interchangeable.
      #
      # The configuration, not the client, is the wire: `#evaluation` pairs it
      # with the transport, so a host can store the settings and rebuild the
      # model. A configuration rendered or serialized never states the
      # credential (`Wire::Secret`).
      struct Jev(T)
        include Crig::Decision::Source

        # The settings this client sends with.
        getter config : JevConfig
        # How the payload travels.
        getter transport : T

        def initialize(@config : JevConfig, @transport : T)
        end

        # `jev-latest` at the Typesafe API with `token`, on the bundled
        # transport.
        def self.new(
          token : String | Crig::Wire::Secret,
          model : String = JEV_DEFAULT_MODEL,
          endpoint : String = JEV_ENDPOINT,
        ) : Jev(DefaultTransport)
          JevConfig.new(token, model, endpoint).client
        end

        # The credential from `JEV_TOKEN`, on the bundled transport.
        def self.from_env : Jev(DefaultTransport)
          JevConfig.from_env.client
        end

        # The same settings, sending through `transport`.
        def with_http(transport : H) : Jev(H) forall H
          Jev(H).new(@config, transport)
        end

        # The evaluation model: the configured Jev model on this client's
        # transport.
        def evaluation : Crig::Driver::Model(JevConfig, T)
          Crig::Driver::Model(JevConfig, T).new(@config, @transport)
        end

        # Answer `query` about `state` through this client (upstream's
        # `Evaluate` implementation for the model).
        def evaluate(state, query : Q) forall Q
          Evaluate.call(evaluation, state, query)
        end
      end

      # A configuration builds its client (upstream `JevConfig::connect`/
      # `::client`): `connect` puts it on a transport the caller names, and
      # `client` supplies the bundled one, whose origin is the endpoint's.
      struct JevConfig
        def connect(transport : H) : Jev(H) forall H
          Jev(H).new(self, transport)
        end

        def client : Jev(DefaultTransport)
          connect(DefaultTransport.new(Crig::HttpClient::Native.new(Crig::HttpClient.origin(@endpoint))))
        end
      end
    end
  end
end

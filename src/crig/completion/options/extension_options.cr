require "json"
require "./mapper"

module Crig
  module Completion
    module Options
      # A provider's typed request options (upstream `ExtensionOptions`, v0.44
      # #2750). An includer is an object of sections — the shared `SHARED` key and
      # one per route API — each an object of body keys.
      #
      # Upstream derives `Serialize`; the port states `#sections` instead, because
      # a provider's options are plain data here and a section is a JSON object
      # either way. A type that serves as the options of several providers names
      # one of them in `#provider`, and is stored for the others with
      # `ProviderOptions#with`.
      module ExtensionOptions
        # The provider these options are for: the entry `ProviderOptions#set`
        # stores them under.
        abstract def provider : String

        # The sections these options write: the shared key and route APIs, each
        # an object of body keys. An empty section is dropped.
        abstract def sections : Hash(String, JSON::Any)

        # The top-level body keys `target` cannot send for `request`, each with
        # the reason. Each one set is reported through the request's
        # `OnUnsupported` policy under the name `"<provider>.<section>.<field>"`.
        # A provider whose every field is always deliverable inherits this
        # answer, which refuses nothing.
        def unsupported(
          target : Mapper,
          request : Request::CompletionRequest,
        ) : Array(Tuple(String, String))
          [] of Tuple(String, String)
        end
      end
    end
  end
end

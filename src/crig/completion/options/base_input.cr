module Crig
  module Completion
    module Options
      # The base builder's view of the options and the layers above it
      # (upstream `BaseInput`, v0.44 #2750): it reads them and cannot write them.
      #
      # Upstream hands it as `&mut` so `raw_tools` can be taken once; the port
      # hands the same facts read-only, so a base builder that asks twice gets the
      # same answer (documented divergence — nothing observable changes, since
      # upstream's second call answers an empty list).
      struct BaseInput
        # The wire building the body, for a refusal that names it.
        getter wire : Mapper
        # The request being encoded.
        getter request : Request::CompletionRequest
        # The cache retention the mapping honoured through `Send` or `Place`, for
        # markers inside the body's arrays.
        getter cache : CacheRetention?
        # The value the layers above the base give each key, merged as the body
        # merges them.
        getter upper : Hash(String, JSON::Any)
        # `additional_params.tools`, taken out of the raw layer so the base
        # appends the caller's tools after the request's own.
        getter raw_tools_value : JSON::Any?

        def initialize(
          @wire : Mapper,
          @request : Request::CompletionRequest,
          @cache : CacheRetention?,
          @upper : Hash(String, JSON::Any),
          @raw_tools_value : JSON::Any?,
        )
        end

        # The value top-level `key` gets from the mapped options and
        # `additional_params`, merged as the body merges them. Read only, so it
        # cannot rank anything.
        def param(key : String) : JSON::Any?
          @upper[key]?
        end

        # Report a cache marker the base cannot place, under the name `cache`: an
        # `UnsupportedOption` failure under `OnUnsupported::Error`, a warning under
        # `OnUnsupported::Ignore`.
        def refuse_cache(reason : String) : Nil
          Merge.refuse_option(@wire, @request, "cache", reason)
        end

        # `additional_params.tools` for the base to append after the request's own
        # tools, empty when unset. A value that is not an array is refused, as
        # upstream refuses it.
        def raw_tools : Array(JSON::Any)
          tools = @raw_tools_value
          return [] of JSON::Any if tools.nil? || tools.raw.nil?

          tools.as_a? || raise Crig::EncodeError.request(
            "`additional_params.tools` must be an array, got #{tools.to_json}",
          )
        end
      end
    end
  end
end

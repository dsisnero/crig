module Crig
  module Completion
    module Options
      # The layers a completion body is merged from (upstream
      # `completion/options/merge.rs`, v0.44 #2750). `FinalBody.request_params` is
      # the one caller: a wire hands it a base builder and the merge lands the
      # mapped options, then `additional_params`, in that order.
      module Merge
        # A wire's answers after the request's policy: what to send, the retention
        # the base may place markers for, and the options skipped under
        # `OnUnsupported::Ignore`.
        struct Settled
          getter sends : Array(Hash(String, JSON::Any))
          getter cache : CacheRetention?
          getter ignored : Array(String)

          def initialize(
            @sends : Array(Hash(String, JSON::Any)),
            @cache : CacheRetention?,
            @ignored : Array(String),
          )
          end
        end

        # Merge `upper` into `body`: objects key by key, recursively; any other
        # value — `null` and arrays included — replaces.
        def self.deep_merge(body : Hash(String, JSON::Any), upper : Hash(String, JSON::Any)) : Nil
          upper.each do |key, value|
            lower = body[key]?
            if lower && (lower_object = lower.as_h?) && (upper_object = value.as_h?)
              deep_merge(lower_object, upper_object)
            else
              # Each layer owns its JSON tree, as serde_json's owned Values
              # do upstream. Later layers must not rewrite the request's
              # provider options through an aliased nested object.
              body[key] = value.clone
            end
          end
        end

        # `wire`'s answer for every option of `request`, with each refusal
        # reported under the request's policy: an error under
        # `OnUnsupported::Error`, a warning under `OnUnsupported::Ignore`, where
        # the option is skipped. A wire that answers an option wrongly is refused
        # by name, because that is a port defect rather than a provider's
        # limitation.
        def self.settle(wire : Mapper, request : Request::CompletionRequest) : Settled
          fields = request.options.fields
          set = fields.set
          map = wire.map_options(request, fields)
          provider = wire.describe.name
          sends = [] of Hash(String, JSON::Any)
          ignored = [] of String
          cache = nil.as(CacheRetention?)

          map.slots.each_with_index do |(option, mapping), index|
            is_set = set[index]
            next if !is_set && mapping.nothing?

            fail(provider, unset_answer(option)) unless is_set
            case mapping.kind
            when .nothing?
              fail(provider, "answered `Mapping::Nothing` for the option `#{option}`, which the request sets")
            when .send?
              sends << send_object(provider, option, mapping)
              cache = request.options.cache if option == "cache"
            when .omit?
              Log.debug { "#{provider}: option=#{option} reason=#{mapping.reason}: honoured by sending nothing" }
            when .place?
              unless option == "cache"
                fail(provider, "answered `Mapping::Place` for the option `#{option}`; only `cache` places markers")
              end
              cache = request.options.cache
            when .unsupported?
              refuse_option(wire, request, option, mapping.reason || "")
              ignored << option
            end
          end

          Settled.new(sends, cache, ignored)
        end

        # Report every refused option of `request` for `wire` under the request's
        # policy, and fail a wire whose answers break the mapping contract
        # (upstream's `options::check`). It runs before a wire encodes, so a
        # request the wire cannot honour reaches no encoder and no transport.
        # Upstream clears each ignored option here so it is reported once; the
        # port's request is immutable and the merge is stateless, so an
        # `Ignore`-policy refusal is also logged by the merge itself (documented
        # divergence — a second warning, never a second failure).
        def self.check(wire : Mapper, request : Request::CompletionRequest) : Nil
          # A provider entry whose options did not serialize fails every request
          # carrying it, whichever provider the request goes to.
          if error = request.provider_options.failure
            raise Crig::EncodeError.request(error)
          end
          settle(wire, request)
          provider_layer(wire, request).refused.each do |(provider, section, field, reason)|
            refuse_option(wire, request, "#{provider}.#{section}.#{field}", reason)
          end
          nil
        end

        # The provider-options layer `wire` reads from `request`: the `SHARED`
        # section, then the section named by the wire's API, merged (a section for
        # another route is skipped). Each field the entry's typed options refuse
        # for this wire is taken out and reported by the section it came from
        # (upstream `provider_layer`, v0.44 #2750).
        struct ProviderLayer
          getter fields : Hash(String, JSON::Any)
          # `{provider, section, field, reason}` per refused field.
          getter refused : Array(Tuple(String, String, String, String))

          def initialize(
            @fields : Hash(String, JSON::Any),
            @refused : Array(Tuple(String, String, String, String)),
          )
          end
        end

        # `request`'s provider options as `wire` reads them.
        def self.provider_layer(wire : Mapper, request : Request::CompletionRequest) : ProviderLayer
          fields = Hash(String, JSON::Any).new
          refused = [] of Tuple(String, String, String, String)
          provider = wire.describe.name
          sections = request.provider_options.get(provider)
          return ProviderLayer.new(fields, refused) unless sections

          api = wire.describe.api
          sections.each do |name, section|
            next unless name == ProviderOptions::SHARED || name == api

            object = section.as_h?
            deep_merge(fields, object) if object
          end

          request.provider_options.refusals(provider, wire, request).each do |(field, reason)|
            next unless fields.has_key?(field)

            fields.delete(field)
            from_route = api.try do |route|
              sections[route]?.try(&.as_h?).try(&.has_key?(field)) || false
            end
            refused << {provider, from_route ? (api || ProviderOptions::SHARED) : ProviderOptions::SHARED, field, reason}
          end
          ProviderLayer.new(fields, refused)
        end

        # The object a `Send` merges, refused when it is not a JSON object.
        private def self.send_object(provider : String, option : String, mapping : Mapping) : Hash(String, JSON::Any)
          mapping.sent_value.try(&.as_h?) ||
            fail(provider, "sent a value that is not a JSON object for the option `#{option}`")
        end

        # `additional_params` as an object, or empty.
        def self.raw_layer(request : Request::CompletionRequest) : Hash(String, JSON::Any)
          params = request.additional_params
          return Hash(String, JSON::Any).new if params.nil? || params.raw.nil?

          object = params.as_h? || raise Crig::EncodeError.request("`additional_params` must be a JSON object")
          # The merge takes tools out of its own layer, never the request's.
          # Match upstream's cloned map so retries and repeated encodes agree.
          object.dup
        end

        # `raw` placed in the body as `raw_at` says.
        def self.placed(raw : Hash(String, JSON::Any), raw_at : RawAt) : Hash(String, JSON::Any)
          case raw_at.kind
          in .top?
            raw
          in .under?
            return Hash(String, JSON::Any).new if raw.empty?

            value = JSON::Any.new(raw)
            (raw_at.pointer || "").split('/').reject(&.empty?).reverse_each do |key|
              value = JSON::Any.new({key => value})
            end
            value.as_h? || Hash(String, JSON::Any).new
          in .split?
            body = Hash(String, JSON::Any).new
            under = Hash(String, JSON::Any).new
            rest = raw_at.rest || ""
            raw.each do |key, value|
              if key == rest || raw_at.top.includes?(key)
                deep_merge(body, {key => value})
              else
                under[key] = value
              end
            end
            deep_merge(body, {rest => JSON::Any.new(under)}) unless under.empty?
            body
          in .ignored?
            unless raw.empty?
              Log.warn { "#{raw_at.warning}: additional_params skipped" }
            end
            Hash(String, JSON::Any).new
          end
        end

        # The layers above the base, merged: the mapped options, then the raw
        # layer as placed.
        def self.upper_layers(
          sends : Array(Hash(String, JSON::Any)),
          provider : Hash(String, JSON::Any),
          raw : Hash(String, JSON::Any),
        ) : Hash(String, JSON::Any)
          upper = Hash(String, JSON::Any).new
          sends.each { |send| deep_merge(upper, send) }
          deep_merge(upper, provider)
          deep_merge(upper, raw)
          upper
        end

        # The value top-level `key` gets from the mapped options and
        # `additional_params`, merged as `request_params` merges them, with no
        # base. For a reader that runs before encoding and must agree with the
        # body. It reports nothing — a refused option simply adds nothing here —
        # and a wire's `map_options` must not call it, since it calls
        # `map_options`.
        def self.param(wire : Mapper, request : Request::CompletionRequest, key : String) : JSON::Any?
          upper = Hash(String, JSON::Any).new
          wire.map_options(request, request.options.fields).slots.each do |(_, mapping)|
            object = mapping.sent_value.try(&.as_h?)
            deep_merge(upper, object) if object
          end
          deep_merge(upper, provider_layer(wire, request).fields)
          params = request.additional_params.try(&.as_h?)
          deep_merge(upper, params) if params
          upper[key]?
        end

        # A part of a final body that a model's catalog entry says the API
        # rejects: a top-level body key, or `tools` for the request's tools, and
        # why. Found on the final body, because `additional_params` can set the
        # same keys.
        struct CatalogRefusal
          getter field : String
          getter reason : String

          def initialize(@field : String, @reason : String)
          end
        end

        # `body` after the refusals `wire`'s model entry makes of it (upstream
        # `catalog_refusals`). A request that sets no generation options is sent
        # as built, and the provider decides. Otherwise each refusal goes through
        # the request's policy under the name of its body key: an error under
        # `OnUnsupported::Error`; under `OnUnsupported::Ignore` a warning, and a
        # field rig wrote from a typed source is left out of the body. A key whose
        # value `additional_params` sets, and the request's `tools`, are sent as
        # written.
        #
        # Upstream takes a `FinalBody`; the port's encoders hold the merged body
        # as a hash at the point of the check (the Responses rewrites run on it
        # there), so this is the same policy over that shape.
        def self.catalog_refusals(
          wire : Mapper,
          request : Request::CompletionRequest,
          body : Hash(String, JSON::Any),
          refusals : Array(CatalogRefusal),
        ) : Hash(String, JSON::Any)
          provider = wire.describe.name
          model = model_of(wire, request)
          if request.options.default?
            refusals.each do |refusal|
              Log.debug do
                "option=#{refusal.field} provider=#{provider} model=#{model}: " \
                "catalog refusal not applied: the request sets no generation options"
              end
            end
            return body
          end
          refusals.each do |refusal|
            case request.options.unsupported_policy
            in .error?
              raise Crig::EncodeError.unsupported(
                UnsupportedOption.new(refusal.field, provider, model, refusal.reason),
              )
            in .ignore?
            end
            # A field rig wrote from a typed source is the request's own field, a
            # mapped option's send or a provider option; anything else in the body
            # came from the caller's raw parameters and is sent as written. The
            # port's preparation folds those layers into `additional_params`, so
            # the caller's own key is no longer separable there; a raw value
            # identical to the typed one then reads as typed (documented
            # divergence — every pinned cell uses distinct values).
            written = typed_value(wire, request, refusal.field)
            typed = refusal.field != "tools" && !written.nil? && body[refusal.field]? == written
            body.delete(refusal.field) if typed
            written = typed ? "option skipped: the model's catalog entry refuses it" : "catalog refusal ignored: sent as written"
            Log.warn do
              "option=#{refusal.field} provider=#{provider} model=#{model} " \
              "reason=#{refusal.reason}: #{written}"
            end
          end
          body
        end

        # The value rig wrote for `field` from a typed source, or nil when rig wrote
        # none: the request's own field, a mapped option's send, or a provider
        # option. See `CatalogRefusal`.
        private def self.typed_value(
          wire : Mapper,
          request : Request::CompletionRequest,
          field : String,
        ) : JSON::Any?
          if field == "temperature"
            return request.temperature.try { |value| JSON::Any.new(value) }
          end
          wire.map_options(request, request.options.fields).slots.each do |(_, mapping)|
            next unless sent = mapping.sent_value.try(&.as_h?)
            next unless sent.has_key?(field)

            return sent[field]?
          end
          provider_layer(wire, request).fields[field]?
        end

        # The model `request` addresses on `wire`.
        def self.model_of(wire : Mapper, request : Request::CompletionRequest) : String
          model = request.model
          return model if model && !model.empty?

          wire.describe.model || ""
        end

        # Report `option` as unsupported for `reason` under the request's policy:
        # an `UnsupportedOption` failure under `OnUnsupported::Error`, a warning
        # under `OnUnsupported::Ignore`. A base builder reports a cache marker it
        # cannot place through this, by the name `cache`.
        def self.refuse_option(
          wire : Mapper,
          request : Request::CompletionRequest,
          option : String,
          reason : String,
        ) : Nil
          provider = wire.describe.name
          model = model_of(wire, request)
          case request.options.unsupported_policy
          in .error?
            raise Crig::EncodeError.unsupported(
              UnsupportedOption.new(option, provider, model, reason),
            )
          in .ignore?
            Log.warn do
              "option=#{option} provider=#{provider} model=#{model} reason=#{reason}: " \
              "option skipped: the provider cannot honour it"
            end
          end
        end

        private def self.unset_answer(option : String) : String
          "answered the option `#{option}`, which the request does not set; " \
          "an unset option answers `Mapping::Nothing` (see `Mapping.of`)"
        end

        private def self.fail(provider : String, what : String) : NoReturn
          raise Crig::EncodeError.request("#{provider} #{what}")
        end
      end
    end
  end
end

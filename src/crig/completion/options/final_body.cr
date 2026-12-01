require "./body_rewrite"

module Crig
  module Completion
    module Options
      # A merged request body (upstream `FinalBody`, v0.44 #2750). Its field is
      # private to this type and `#initialize` is private, so only
      # `FinalBody.request_params` builds one — upstream states the same with a
      # module-private field — and a wire reads the result through `#[]`,
      # `#pointer` and `#into_body`.
      #
      # The merge order is the contract: the wire's own encoding of the request
      # (its base builder), then the mapped options, then the provider's typed
      # options (the shared section and the route's), then `additional_params`.
      struct FinalBody
        @body : Hash(String, JSON::Any)

        private def initialize(body : Hash(String, JSON::Any))
          @body = body
        end

        # The body `wire` sends for `request`. Each refused option is reported
        # under the request's policy first, then `base` encodes the request, and
        # the merge lands the mapped options and `additional_params` (as `raw_at`
        # places them) above it.
        def self.request_params(
          wire : Mapper,
          request : Request::CompletionRequest,
          raw_at : RawAt = RawAt.top,
          rewrite : BodyRewrite? = nil,
          &base : BaseInput -> Hash(String, JSON::Any)
        ) : self
          settled = Merge.settle(wire, request)
          provider = Merge.provider_layer(wire, request)
          raw = Merge.raw_layer(request)
          rewrite.try(&.raw(raw))
          # `additional_params.tools` belongs at the top level, where the base
          # appends it after the request's own tools; a layer placed under a
          # pointer keeps its tools with it.
          raw_tools = JSON::Any.new(nil)
          case raw_at.kind
          in .top?, .split?
            raw_tools = raw.delete("tools") || JSON::Any.new(nil)
          in .under?, .ignored?
          end
          raw = Merge.placed(raw, raw_at)
          upper = Merge.upper_layers(settled.sends, provider.fields, raw)
          input = BaseInput.new(wire, request, settled.cache, upper, raw_tools)
          body = base.call(input)
          settled.sends.each { |send| Merge.deep_merge(body, send) }
          Merge.deep_merge(body, provider.fields)
          Merge.deep_merge(body, raw)
          rewrite.try(&.apply(body))
          new(body)
        end

        # Whether the body has no key.
        def empty? : Bool
          @body.empty?
        end

        # The top-level value of `key`.
        def [](key : String) : JSON::Any?
          @body[key]?
        end

        # The value at the JSON pointer `pointer` (`/a/b`), or nil.
        def pointer(pointer : String) : JSON::Any?
          path = pointer.lstrip('/')
          return if path.empty?

          value = nil.as(JSON::Any?)
          path.split('/').each do |segment|
            key = segment.gsub("~1", "/").gsub("~0", "~")
            value = value.nil? ? @body[key]? : value.try(&.as_h?).try { |object| object[key]? }
            return if value.nil?
          end
          value
        end

        # The request bytes of an HTTP completion wire: the body as compact JSON.
        # This is the one door to them, so nothing writes to a body after the merge.
        def into_body : String
          JSON.build { |json| to_json(json) }
        end

        def to_json(json : JSON::Builder) : Nil
          JSON::Any.new(@body).to_json(json)
        end
      end
    end
  end
end

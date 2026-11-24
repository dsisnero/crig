module Crig
  module Completion
    module Options
      # Where the raw layer, `additional_params`, lands in the request body
      # (upstream `RawAt`, v0.44 #2750). Data, not code: a wire states it once and
      # the merge places the caller's parameters accordingly.
      struct RawAt
        enum Kind
          # At the top level of the body.
          Top
          # Under the object at this JSON pointer (Bedrock's
          # `/additionalModelRequestFields`).
          Under
          # The keys in `top`, and the key `rest` names, at the top level; every
          # other key under `rest` (Ollama's native `options`).
          Split
          # Not merged: the provider rejects pass-through parameters, so a
          # non-empty raw layer is skipped with this warning.
          Ignored
        end

        getter kind : Kind
        # The pointer an `Under` places the layer at.
        getter pointer : String?
        # The keys a `Split` keeps at the top level.
        getter top : Array(String)
        # The key a `Split` puts every other key under.
        getter rest : String?
        # Why an `Ignored` layer is skipped.
        getter warning : String?

        private def initialize(
          @kind : Kind,
          @pointer : String? = nil,
          @top : Array(String) = [] of String,
          @rest : String? = nil,
          @warning : String? = nil,
        )
        end

        def self.top : self
          new(Kind::Top)
        end

        def self.under(pointer : String) : self
          new(Kind::Under, pointer: pointer)
        end

        def self.split(top : Array(String), rest : String) : self
          new(Kind::Split, top: top, rest: rest)
        end

        def self.ignored(warning : String) : self
          new(Kind::Ignored, warning: warning)
        end
      end
    end
  end
end

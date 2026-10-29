module Crig
  module Providers
    module OpenAI
      module Wire
        # The backend a router forwards to (upstream `wire::SubRoute`, #2538).
        # Only the Hugging Face router models one today; a dialect whose model
        # identifier or route depends on the backend reads it here.
        struct SubRoute
          enum Kind
            # Hugging Face's own inference backend: the only one that serves
            # transcription and image generation.
            HFInference
            # Together AI, through the router.
            Together
            # SambaNova, through the router.
            SambaNova
            # Fireworks AI, which addresses models by a qualified id.
            Fireworks
            # Hyperbolic, through the router.
            Hyperbolic
            # Nebius, through the router.
            Nebius
            # Novita, through the router.
            Novita
            # A route this build does not name.
            Custom
          end

          # The prefix Fireworks addresses models under.
          FIREWORKS_PREFIX = "accounts/fireworks/models/"

          getter kind : Kind
          # The slug a `Custom` route names; nil for every other kind.
          getter custom_route : String?

          def initialize(@kind : Kind = Kind::HFInference, @custom_route : String? = nil)
          end

          def self.default : self
            new
          end

          def self.hf_inference : self
            new(Kind::HFInference)
          end

          def self.together : self
            new(Kind::Together)
          end

          def self.sambanova : self
            new(Kind::SambaNova)
          end

          def self.fireworks : self
            new(Kind::Fireworks)
          end

          def self.hyperbolic : self
            new(Kind::Hyperbolic)
          end

          def self.nebius : self
            new(Kind::Nebius)
          end

          def self.novita : self
            new(Kind::Novita)
          end

          # A route this build does not name, addressed by its slug.
          def self.custom(route : String) : self
            new(Kind::Custom, route)
          end

          # The router's slug for this backend, which is also how it is
          # displayed.
          def slug : String
            case @kind
            in .hf_inference? then "hf-inference/models"
            in .together?     then "together"
            in .samba_nova?   then "sambanova"
            in .fireworks?    then "fireworks-ai"
            in .hyperbolic?   then "hyperbolic"
            in .nebius?       then "nebius"
            in .novita?       then "novita"
            in .custom?       then @custom_route || ""
            end
          end

          # `model` as this backend addresses it. Fireworks qualifies an
          # identifier under its own prefix, unless it is already there, so the
          # rewrite can run on a per-request override without doubling it.
          # Every other backend addresses models unchanged.
          def model_identifier(model : String) : String
            return model unless @kind.fireworks?
            return model if model.starts_with?(FIREWORKS_PREFIX)

            "#{FIREWORKS_PREFIX}#{model}"
          end

          # Whether this backend serves the endpoints that address the model
          # through the URL (transcription, image generation).
          def serves_model_routed_endpoints? : Bool
            @kind.hf_inference?
          end

          def to_s(io : IO) : Nil
            io << slug
          end
        end
      end
    end
  end
end

module Crig
  module Providers
    module OpenAI
      module Wire
        # Which widths a request may name for one embedding model (upstream
        # `wire::AcceptedWidths`, #2538).
        struct AcceptedWidths
          enum Kind
            # The model emits one width and reads no width field, so any value
            # but its own native width asks for a parameter the provider does
            # not accept there.
            Fixed
            # The model truncates to any width in `min..=max`.
            Range
          end

          getter kind : Kind
          # Narrowest width the provider honours (a `Range`).
          getter min : Int32
          # Widest width the provider honours (a `Range`).
          getter max : Int32
          # Static error clause describing the accepted bounds, which must
          # agree with `min` and `max`.
          getter requirement : String

          def initialize(
            @kind : Kind,
            @min : Int32 = 0,
            @max : Int32 = 0,
            @requirement : String = "",
          )
          end

          # A model that emits one width and accepts no request for another.
          def self.fixed : self
            new(Kind::Fixed)
          end

          # A model that truncates to any width in `min..=max`.
          def self.range(min : Int32, max : Int32, requirement : String) : self
            new(Kind::Range, min, max, requirement)
          end

          # Whether `width` is inside a documented range.
          def includes?(width : Int32) : Bool
            @min <= width && width <= @max
          end
        end

        # One embedding model's width contract (upstream `wire::ModelWidth`,
        # #2538): the width it returns unasked, and the widths it will honour
        # when asked.
        #
        # Stated per model rather than per dialect because a dialect serves
        # models of different widths, and a model's default is not always its
        # maximum.
        struct ModelWidth
          # The model identifier, as the `model` field spells it.
          getter model : String
          # Default width reported when no width is requested. `nil` when the
          # model is configurable with no documented native width.
          getter default : Int32?
          # The widths a request may name.
          getter accepted : AcceptedWidths

          def initialize(@model : String, @default : Int32?, @accepted : AcceptedWidths)
          end
        end

        # Which field a requested width goes in (upstream
        # `wire::DimensionsField`, #2538).
        enum DimensionsField
          # OpenAI's `dimensions`.
          Dimensions
          # Mistral's Codestral Embed: `output_dimension`.
          OutputDimension
          # A server that reads no width field at all (`llama-server`), so
          # sending one would leave `ndims` describing vectors it never
          # returned.
          Ignored

          # The body field's name, or nil for a dialect that reads no width.
          def field : String?
            case self
            in .dimensions?       then "dimensions"
            in .output_dimension? then "output_dimension"
            in .ignored?          then nil
            end
          end
        end

        # What a dialect's embeddings endpoint accepts (upstream
        # `wire::EmbeddingQuirks`, #2538).
        struct EmbeddingQuirks
          # Most inputs the provider embeds in one request.
          getter max_documents : Int32
          # Whether a successful reply must carry usage.
          getter? requires_usage : Bool
          # Whether the provider accepts `encoding_format`.
          getter? supports_encoding_format : Bool
          # Whether the provider accepts `user`.
          getter? supports_user : Bool
          # Whether the model is a body field (false for Azure, which addresses
          # a deployment through the URL).
          getter? sends_model_field : Bool
          # Which field a requested width goes in.
          getter dimensions : DimensionsField
          # Model width contracts used for capability reporting and request
          # validation, consulted before the shared OpenAI width table.
          getter widths : Array(ModelWidth)
          # The `requirement` clause refusing a declared width of zero, or nil
          # for a dialect that lets zero through as rig's own "unknown"
          # sentinel rather than a claim.
          getter refuse_zero_width : String?

          def initialize(
            @max_documents : Int32 = 1024,
            @requires_usage : Bool = true,
            @supports_encoding_format : Bool = true,
            @supports_user : Bool = true,
            @sends_model_field : Bool = true,
            @dimensions : DimensionsField = DimensionsField::Dimensions,
            @widths : Array(ModelWidth) = [] of ModelWidth,
            @refuse_zero_width : String? = nil,
          )
          end

          # OpenAI's own embeddings contract, which most dialects inherit.
          def self.openai : self
            new
          end

          # The width contract this dialect documents for `model`, if any.
          def width_of(model : String) : ModelWidth?
            @widths.find { |width| width.model == model }
          end
        end
      end
    end
  end
end

module Crig::Providers::OpenAI::Wire::Chat
  # Which vendor's catalog entries and naming rule decide whether a dialect's
  # models read images (upstream `providers/openai/wire/chat.rs::image_rule` and
  # `reads_images`, #2713). One table serves every Chat dialect: the OpenAI wire,
  # Azure (which reads OpenAI's models the same way), each vendor whose own rule
  # upstream keeps beside its wire, and a default for a vendor it has no rule
  # for — its unlisted models read them.
  module ImagePolicy
    # A vendor's rule: the catalog vendor to look the model up under, and the
    # naming rule for an id that vendor's catalog does not list.
    alias Rule = Tuple(String, Proc(String, Bool))

    # The rule `dialect` reads, or nil for a dialect that takes text content
    # only (DeepSeek's API answers an image part with a 400; Mira's gateway
    # takes text, whatever the model).
    def self.rule(dialect : String) : Rule?
      case dialect
      when "deepseek", "mira"
        nil
      when "groq"
        {"groq", ->(model : String) { model.includes?("llama-4") }}
      when "mistral", "mistralai"
        {"mistral", ->(model : String) { !(model.starts_with?("codestral") || model.starts_with?("devstral")) }}
      when "openai", "azure.openai"
        {"openai", ->(model : String) { Crig::Providers::OpenAI.reads_images?(model) }}
      when "xai", "x-ai"
        {"xai", ->(model : String) { Crig::Providers::XAI.reads_images?(model) }}
      when "cohere"
        {"cohere", ->(model : String) { Crig::Providers::Cohere.reads_images?(model) }}
      when "zai", "z-ai"
        {"zai", ->(model : String) { Crig::Providers::ZAI.reads_images?(model) }}
      when "moonshot", "moonshotai"
        {"moonshot", ->(model : String) { Crig::Providers::Moonshot.reads_images?(model) }}
      when "minimax"
        {"minimax", ->(model : String) { Crig::Providers::MiniMax.reads_images?(model) }}
      when "xiaomimimo", "xiaomi"
        {"xiaomimimo", ->(model : String) { Crig::Providers::XiaomiMimo.reads_images?(model) }}
      else
        {dialect, ->(_model : String) { true }}
      end
    end

    # Whether `model` reads user images on `dialect`, as the model catalog lists
    # it or by its vendor's naming rule. OpenRouter names a model
    # `vendor/model`: its own catalog entry decides, and failing that the
    # upstream vendor's rule.
    def self.reads?(dialect : String, rewrite : BodyRewrite, model : String) : Bool
      if rewrite.open_router? && (pair = model.split('/', 2)).size == 2
        return Crig::Catalog::Catalog.reads_images_or(dialect, model) do |_name|
          upstream_rule = rule(pair[0])
          upstream_rule ? upstream_rule[1].call(pair[1]) : false
        end
      end
      entry = rule(dialect) || return false
      Crig::Catalog::Catalog.reads_images_or(entry[0], model) { |name| entry[1].call(name) }
    end
  end
end

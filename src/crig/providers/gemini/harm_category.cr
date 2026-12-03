require "base64"

module Crig::Providers::Gemini
  struct HarmCategory
    enum Kind
      HarmCategoryUnspecified
      HarmCategoryDerogatory
      HarmCategoryToxicity
      HarmCategoryViolence
      HarmCategorySexually
      HarmCategoryMedical
      HarmCategoryDangerous
      HarmCategoryHarassment
      HarmCategoryHateSpeech
      HarmCategorySexuallyExplicit
      HarmCategoryDangerousContent
      HarmCategoryCivicIntegrity
      # Request-only: a category the API's safety filters take but its
      # ratings do not report (upstream's extension names it for requests).
      HarmCategoryJailbreak
      Unknown
    end

    getter kind : Kind
    getter raw : String?

    HarmCategoryUnspecified      = new(Kind::HarmCategoryUnspecified)
    HarmCategoryDerogatory       = new(Kind::HarmCategoryDerogatory)
    HarmCategoryToxicity         = new(Kind::HarmCategoryToxicity)
    HarmCategoryViolence         = new(Kind::HarmCategoryViolence)
    HarmCategorySexually         = new(Kind::HarmCategorySexually)
    HarmCategoryMedical          = new(Kind::HarmCategoryMedical)
    HarmCategoryDangerous        = new(Kind::HarmCategoryDangerous)
    HarmCategoryHarassment       = new(Kind::HarmCategoryHarassment)
    HarmCategoryHateSpeech       = new(Kind::HarmCategoryHateSpeech)
    HarmCategorySexuallyExplicit = new(Kind::HarmCategorySexuallyExplicit)
    HarmCategoryDangerousContent = new(Kind::HarmCategoryDangerousContent)
    HarmCategoryCivicIntegrity   = new(Kind::HarmCategoryCivicIntegrity)
    HarmCategoryJailbreak        = new(Kind::HarmCategoryJailbreak)

    def initialize(@kind : Kind, @raw : String? = nil)
    end

    # ameba:disable Metrics/CyclomaticComplexity
    def self.parse(value : String) : self
      case value
      when "HARM_CATEGORY_UNSPECIFIED"       then HarmCategoryUnspecified
      when "HARM_CATEGORY_DEROGATORY"        then HarmCategoryDerogatory
      when "HARM_CATEGORY_TOXICITY"          then HarmCategoryToxicity
      when "HARM_CATEGORY_VIOLENCE"          then HarmCategoryViolence
      when "HARM_CATEGORY_SEXUALLY"          then HarmCategorySexually
      when "HARM_CATEGORY_MEDICAL"           then HarmCategoryMedical
      when "HARM_CATEGORY_DANGEROUS"         then HarmCategoryDangerous
      when "HARM_CATEGORY_HARASSMENT"        then HarmCategoryHarassment
      when "HARM_CATEGORY_HATE_SPEECH"       then HarmCategoryHateSpeech
      when "HARM_CATEGORY_SEXUALLY_EXPLICIT" then HarmCategorySexuallyExplicit
      when "HARM_CATEGORY_DANGEROUS_CONTENT" then HarmCategoryDangerousContent
      when "HARM_CATEGORY_CIVIC_INTEGRITY"   then HarmCategoryCivicIntegrity
      when "HARM_CATEGORY_JAILBREAK"         then HarmCategoryJailbreak
      else                                        new(Kind::Unknown, value)
      end
    end

    # ameba:enable Metrics/CyclomaticComplexity

    def self.new(pull : JSON::PullParser) : self
      parse(pull.read_string)
    end

    def unknown? : Bool
      @kind.unknown?
    end

    def to_wire : String
      case @kind
      in .harm_category_unspecified?       then "HARM_CATEGORY_UNSPECIFIED"
      in .harm_category_derogatory?        then "HARM_CATEGORY_DEROGATORY"
      in .harm_category_toxicity?          then "HARM_CATEGORY_TOXICITY"
      in .harm_category_violence?          then "HARM_CATEGORY_VIOLENCE"
      in .harm_category_sexually?          then "HARM_CATEGORY_SEXUALLY"
      in .harm_category_medical?           then "HARM_CATEGORY_MEDICAL"
      in .harm_category_dangerous?         then "HARM_CATEGORY_DANGEROUS"
      in .harm_category_harassment?        then "HARM_CATEGORY_HARASSMENT"
      in .harm_category_hate_speech?       then "HARM_CATEGORY_HATE_SPEECH"
      in .harm_category_sexually_explicit? then "HARM_CATEGORY_SEXUALLY_EXPLICIT"
      in .harm_category_dangerous_content? then "HARM_CATEGORY_DANGEROUS_CONTENT"
      in .harm_category_civic_integrity?   then "HARM_CATEGORY_CIVIC_INTEGRITY"
      in .harm_category_jailbreak?         then "HARM_CATEGORY_JAILBREAK"
      in .unknown?                         then @raw || "UNKNOWN"
      end
    end

    # The Interactions spelling of the category, such as `hate_speech`
    # (upstream's `HarmCategory::interactions`). A category the Interactions
    # API does not name has none, which the writer reports.
    def to_interactions_wire : String
      case @kind
      in .harm_category_harassment?        then "harassment"
      in .harm_category_hate_speech?       then "hate_speech"
      in .harm_category_sexually_explicit? then "sexually_explicit"
      in .harm_category_dangerous_content? then "dangerous_content"
      in .harm_category_civic_integrity?   then "civic_integrity"
      in .harm_category_jailbreak?         then "jailbreak"
      in .harm_category_unspecified?, .harm_category_derogatory?, .harm_category_toxicity?,
         .harm_category_violence?, .harm_category_sexually?, .harm_category_medical?,
         .harm_category_dangerous?, .unknown?
        raise Crig::EncodeError.request(
          "Gemini interactions safety settings name only harassment, hate_speech, " \
          "sexually_explicit, dangerous_content, civic_integrity and jailbreak; " \
          "`#{to_wire}` has no Interactions spelling")
      end
    end

    def to_json(json : JSON::Builder) : Nil
      json.string(to_wire)
    end

    def to_s(io : IO) : Nil
      io << to_wire
    end
  end
end

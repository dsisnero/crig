module Crig::Providers::Gemini::Interactions
  struct SpeechConfig
    include JSON::Serializable

    getter voice : String?
    getter language : String?
    getter speaker : String?

    def initialize(@voice : String? = nil, @language : String? = nil, @speaker : String? = nil)
    end

    # Speak with `voice`.
    def self.voice(voice : String) : self
      new(voice: voice)
    end

    # `language`.
    def language(language : String) : self
      self.class.new(@voice, language, @speaker)
    end

    # `speaker`: the name the prompt gives the speaker.
    def speaker(speaker : String) : self
      self.class.new(@voice, @language, speaker)
    end
  end
end

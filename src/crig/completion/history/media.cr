module Crig::Completion::History
  struct Media
    getter value : Crig::Completion::Image | Crig::Completion::Audio | Crig::Completion::Video | Crig::Completion::Document
    getter place : Place?

    def initialize(@value : Crig::Completion::Image, @place : Place)
    end

    def initialize(@value : Crig::Completion::Audio | Crig::Completion::Video | Crig::Completion::Document)
      @place = nil
    end

    def image : Crig::Completion::Image?
      @value.as?(Crig::Completion::Image)
    end
  end
end

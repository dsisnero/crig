module Crig::Providers::Gemini::Interactions
  # One indexed step stays open until step.stop states its provider item complete.
  class OpenStep
    getter kind : String
    getter step : JSON::Any
    getter items = [] of {UInt64, JSON::Any}
    property arguments = ""

    def initialize(@kind : String, @step : JSON::Any)
    end
  end
end

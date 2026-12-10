require "../agent/model_handle"
require "./intent"
require "./keyword_match"

module Crig
  module Routing
    # One routing rule: the prompts whose keywords match it go to `target`
    # (Chronicle's `RouteRule`, without the permissions, cost and fallback
    # policy this port keeps in the application).
    #
    # Selection is deterministic: a lower `priority` wins, then the more
    # specific rule (keywords before intent, intent before neither), then the
    # rule declared first. A route with no keywords matches nothing, so a
    # policy cannot route every prompt by accident.
    struct Route
      # The priority a rule states when it names none (Chronicle's).
      DEFAULT_PRIORITY = 1000

      # The rule's name, as a receipt reports it.
      getter name : String
      # What the route serves, when the caller states it.
      getter intent : Intent?
      # A lower number wins among matching rules.
      getter priority : Int32
      # The words that select this route.
      getter keywords : Array(String)
      # The model that answers a prompt this route matches.
      getter target : ModelHandle

      def initialize(
        @name : String,
        @target : ModelHandle,
        @keywords : Array(String) = [] of String,
        @priority : Int32 = DEFAULT_PRIORITY,
        @intent : Intent? = nil,
      )
      end

      # Whether this route answers `text`.
      def matches?(text : String, max_distance : Int32 = KeywordMatch::DEFAULT_DISTANCE) : Bool
        KeywordMatch.matches?(text, @keywords, max_distance)
      end

      # How many of this route's keywords `text` carries.
      def match_count(text : String, max_distance : Int32 = KeywordMatch::DEFAULT_DISTANCE) : Int32
        KeywordMatch.match_count(text, @keywords, max_distance)
      end

      # How much the rule states: a keyworded rule outranks an intent-only
      # one when both match the same prompt.
      def specificity : Int32
        return 2 unless @keywords.empty?
        return 1 unless @intent.nil?

        0
      end
    end
  end
end

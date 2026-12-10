require "../agent/model_handle"
require "./keyword_match"
require "./route"

module Crig
  module Routing
    # The routes an agent may take, and the model that answers a prompt no
    # route matches. The default is stated here rather than inferred, so the
    # decision is a function of the policy and the prompt alone.
    struct Policy
      # The model a prompt no route matches goes to.
      getter default_model : ModelHandle
      # The rules, in declaration order (which breaks ties).
      getter routes : Array(Route)
      # The edits a keyword may differ by and still match.
      getter match_distance : Int32

      def initialize(
        @default_model : ModelHandle,
        @routes : Array(Route) = [] of Route,
        @match_distance : Int32 = KeywordMatch::DEFAULT_DISTANCE,
      )
        raise ArgumentError.new("a routing policy needs at least one route") if @routes.empty?
        if @match_distance < 0
          raise ArgumentError.new("a routing policy's match distance cannot be negative")
        end
        # A decision names the model it selects, so every candidate is labeled.
        if @default_model.label.nil? || @routes.any? { |route| route.target.label.nil? }
          raise ArgumentError.new("a routing policy labels every model (ModelHandle.named)")
        end
      end

      # Every model this policy can select, the default first and each model
      # once (a route may name the default again).
      def targets : Array(ModelHandle)
        models = [@default_model]
        @routes.each do |route|
          models << route.target unless models.any? { |model| model.label == route.target.label }
        end
        models
      end

      # The route that answers `text`, with the share of its keywords the
      # text carried: the lowest priority wins, then the most specific rule,
      # then the rule declared first.
      def route_for(text : String) : {Route?, Float64}
        matched = [] of {Route, Int32, Int32}
        @routes.each_with_index do |route, index|
          next unless route.matches?(text, @match_distance)

          matched << {route, index, route.match_count(text, @match_distance)}
        end
        return {nil, 0.0} if matched.empty?

        winner = matched.min_by do |entry|
          route, index, _count = entry
          {route.priority, -route.specificity, index}
        end
        route, _index, count = winner
        total = route.keywords.size
        {route, total.zero? ? 0.0 : count.to_f64 / total.to_f64}
      end
    end
  end
end

# The deterministic model chooser: a pure policy that decides which model
# answers a prompt, before any provider call, and records its decision.
#
# Read with [the decision contract](decision.cr): the chooser is the local
# decision API — it answers the same typed questions the Jev service does,
# without a provider. Its policy is informed by the sibling Chronicle project's
# router (`chronicle/src/chronicle/routing.cr`: intent classification by keyword
# priority, a `RouteDecision` receipt, deterministic selection before any model
# call), reduced to what a crig agent can act on: named routes over labeled
# `ModelHandle`s, matched by keywords, selected by priority and specificity, and
# reported as a `RouteDecision` a caller can log.
#
# Both kinds of agent are supported by construction. An agent with no routing
# hook keeps the normal model selection (its own model, or a hook's); an agent
# with `Agent#model_routing` selects deterministically: a prompt that matches no
# route goes to the default model, and a matched prompt goes to that route's
# model. Nothing is sent before the decision.
require "./decision/answer"
require "./decision/choice_answer"
require "./decision/evaluation_result"
require "./decision/source"
require "./agent/model_handle"
require "./routing/hook"
require "./routing/intent"
require "./routing/keyword_match"
require "./routing/policy"
require "./routing/route"
require "./routing/route_decision"
require "./routing/router"

require "./serve/serving_policy"
require "./serve/dispatch"

module Crig
  # Handler serving (upstream `serve`, #2538): the driver's queue and ordering
  # policy as data. The erased-handler runtime that dispatches through it is
  # Phase 12's, so this module holds no dispatch.
  module Serve
  end
end

require "json"
require "./joined_query"
require "./mapped_query"
require "./named_query"
require "./query"
require "./validation_definitions"

module Crig
  module Providers
    module Typesafeai
      # Query composition (upstream `Query::named`/`join`/`map`, #2550).
      module Query
        # Give a standalone question a runtime id.
        def named(id : String)
          NamedQuery(typeof(self)).new(Validation.question_id(id), self)
        end

        # Flatten two object-shaped queries into one request.
        def join(other : Q) forall Q
          JoinedQuery(typeof(self), Q).new(self, other)
        end

        # Project validated answers into an application value.
        def map(mapper : Proc(I, O)) forall I, O
          MappedQuery(typeof(self), I, O).new(self, mapper)
        end
      end
    end
  end
end

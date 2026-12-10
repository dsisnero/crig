# The decision contract: typed questions, their validated answers with the
# distribution each source reported, and the `Source` protocol every decision
# API answers on.
#
# The vocabulary is upstream `rig-typesafeai`'s (`types.rs`, `questions.rs`,
# `decode.rs`, `dynamic.rs`, `validation.rs`, #2550), and it stood under
# `Providers::Typesafeai` until the port made it provider-neutral: the
# questions a caller asks and the answers it reads are the same whether a Jev
# service, a model-backed judge, or a local policy answers them, and only the
# transport differs. `Crig::Providers::Typesafeai` keeps its wire and its
# client; every other implementation of this contract lives where its own
# mechanism does.
require "./provider_error"
require "./decision/label"
require "./decision/question"
require "./decision/answer"
require "./decision/validation"
require "./decision/validation_definitions"
require "./decision/choice_answer"
require "./decision/score_answer"
require "./decision/dynamic_score_answer"
require "./decision/noul_answer"
require "./decision/query"
require "./decision/choice"
require "./decision/score"
require "./decision/dynamic_score"
require "./decision/noul"
require "./decision/named_query"
require "./decision/joined_query"
require "./decision/mapped_query"
require "./decision/question_map"
require "./decision/dynamic_query"
require "./decision/query_composition"
require "./decision/evaluation_result"
require "./decision/source"
require "./decision/eval_source"
require "./decision/source_eval"

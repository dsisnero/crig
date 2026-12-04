require "../spec_helper"
require "../support/history_fold"

# Upstream `test_utils/history/tests.rs`: every completion family runs the same
# guarantee against its own wire — a reply decoded whole and the same reply
# restated as a stream fold into one assistant turn.
private def whole_reply : Array(String)
  [
    HistoryFold.whole([
      Crig::Completion::AssistantContent.reasoning("think"),
      Crig::Completion::AssistantContent.text("answer"),
    ]),
  ]
end

describe HistoryFold do
  it "folds a whole reply and its stream into one turn" do
    HistoryFold.assert_restated_agrees(
      whole_reply,
      [
        HistoryFold.reasoning("think"),
        HistoryFold.text("answer"),
        HistoryFold.finish,
      ],
    )
  end

  it "disagrees when the stream drops a block" do
    expect_raises(Spec::AssertionFailed, "the same turn") do
      HistoryFold.assert_restated_agrees(
        whole_reply,
        [
          HistoryFold.text("answer"),
          HistoryFold.finish,
        ],
      )
    end
  end

  it "compares rig-issued call ids by position" do
    # The wire sent no id, so each decode issues its own; the comparison
    # numbers them rather than comparing the minted values.
    whole = [
      HistoryFold.whole([
        Crig::Completion::AssistantContent.tool_call("", "lookup", JSON.parse("{}")),
      ]),
    ]
    streamed = [
      HistoryFold.call("", "lookup"),
      HistoryFold.finish,
    ]

    HistoryFold.assert_restated_agrees(whole, streamed)
  end

  it "compares call ids the wire sent as they are" do
    whole = [
      HistoryFold.whole([
        Crig::Completion::AssistantContent.tool_call("call_1", "lookup", JSON.parse(%({"q":"x"}))),
      ]),
    ]

    HistoryFold.assert_restated_agrees(whole, [
      HistoryFold.call("call_1", "lookup", %({"q":"x"})),
      HistoryFold.finish,
    ])

    expect_raises(Spec::AssertionFailed, "the same turn") do
      HistoryFold.assert_restated_agrees(whole, [
        HistoryFold.call("call_2", "lookup", %({"q":"x"})),
        HistoryFold.finish,
      ])
    end
  end
end

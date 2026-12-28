"""Local change: a long task keeps every note and command it made, not just the last few."""

from freefall.brain.prompt import build_context, recent
from freefall.tasks import TaskStore
from freefall.types import Frame


def context(**kw):
    frame = Frame(b"\xff\xd8jpeg", 1280, 800, 0.0)
    return build_context(task="t", frame=frame, turn=30, max_turns=60, held="none", feedback=[], **kw)


def test_a_long_task_forgets_no_note_and_no_command():
    text = context(confirmed=[f"click {i} (ok)" for i in range(60)], notes=[f"found {i}." for i in range(40)])
    assert all(f"click {i} (ok)" in text for i in range(60))
    assert all(f"found {i}." in text for i in range(40))


def test_only_a_huge_history_is_cut_and_the_newest_stays():
    assert recent(["a" * 30, "b" * 30, "c" * 30], limit=70) == ["b" * 30, "c" * 30]
    assert recent(["x" * 500], limit=10) == ["x" * 500]
    assert recent([]) == []


def test_the_loop_reads_all_notes_of_the_task():
    store = TaskStore()
    task = store.add("t", activate=True)
    for i in range(40):
        store.note_for(task.id, f"found {i}")
    assert store.notes(task.id, limit=500) == [f"found {i}" for i in range(40)]


def test_the_planner_is_told_the_date():
    import time

    assert time.strftime("Now: %Y-%m-%d %A") in context(confirmed=[])

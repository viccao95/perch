"""Produce local and SSH wire data from the same synthetic turn."""
import base64
import importlib.util
import json
from pathlib import Path
import sqlite3
import tempfile

ROOT = Path(__file__).resolve().parents[1]


def scenario():
    def event(event_type, identity, **fields):
        item = dict(type=event_type, id=identity, **fields)
        return dict(type="event_msg", payload=dict(type="item_completed", turn_id="demo", item=item))

    def tool(kind, key, **fields):
        return dict(type="response_item", payload=dict(type=kind, call_id=key, **fields))

    yield event("UserMessage", "title", content=[{"text": "Orbit 1.0"}])
    yield event("AgentMessage", "step", phase="commentary", content=[{"text": "CI"}])
    yield dict(type="response_item", payload=dict(type="reasoning", text="PRIVATE_FIXTURE"))
    yield tool("function_call_output", None, name="send_message_to_thread",
               output="<codex_delegation><input>echo $path $file</input></codex_delegation>")
    yield tool("function_call_output", "orphan", output="PRIVATE_FIXTURE")
    yield tool("function_call_output", None, name="send_message_to_thread",
               output="<codex_delegation><input>$test PRIVATE_FIXTURE</input></codex_delegation>")
    yield tool("message", None, role="user", content=[dict(type="input_text",
               text="<skill><name>test</name><path>.agents/skills/test/SKILL.md</path>Run the tests.</skill>")])
    yield tool("custom_tool_call", "reader", name="exec", input="read")
    body = "---\nname: test\n---\nRun the tests."
    yield event("CommandExecution", "docs", command=["cat", ".agents/skills/test/SKILL.md"], exit_code=0, aggregated_output=body)
    yield tool("custom_tool_call_output", "reader", output=body)
    yield event("FileChange", "patch", changes={"README.md": "update"})
    yield event("SubAgentActivity", "agent", kind="completed", agent_path="/root/Atlas", agent_thread_id="00000000-0000-0000-0000-000000000001")
    for index in range(7):
        if index == 3:
            yield tool("function_call", "poll", name="wait", arguments="{}")
            yield tool("function_call_output", "poll", output="ok")
        yield event("McpToolCall", f"job-{index}", tool="github.fetch_workflow_run_jobs",
                    server="codex_apps", arguments={"run_id": 42, "token": "SECRET_FIXTURE"},
                    result={"structuredContent": {"status": "completed" if index == 6 else "queued"}})
    yield tool("custom_tool_call", "outer", name="exec", input="const r = await tools.exec_command({cmd:'swift test'})\ntext(r.output.trim().split('\\n').pop())",
               encrypted_content="PRIVATE_FIXTURE")
    yield event("CommandExecution", "shell", command=["swift", "test"], exit_code=0,
                aggregated_output="Compiling Orbit…\n12 tests passed")
    yield tool("custom_tool_call_output", "outer", output=[{"type":"output_text","text":"12 tests passed"}, {"type":"image","data":"PRIVATE_FIXTURE"}])

    yield dict(type="event_msg", payload=dict(type="task_complete", turn_id="demo", last_agent_message="PRIVATE_FIXTURE"))

def generate():
    out = ROOT / "build"
    out.mkdir(exist_ok=True)
    local = b"".join(json.dumps(row).encode() + b"\n" for row in scenario())
    spec = importlib.util.spec_from_file_location("bridge", ROOT / "Sources/bridge.py")
    bridge = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(bridge)
    with tempfile.TemporaryDirectory() as tmp:
        bridge.HOME = bridge.ROOT = Path(tmp).resolve()
        log = bridge.HOME / ".codex/sessions/demo.jsonl"
        log.parent.mkdir(parents=True)
        log.write_bytes(local)
        with sqlite3.connect(bridge.HOME / ".codex/state_5.sqlite") as db:
            db.execute("CREATE TABLE threads(id,archived,rollout_path,cwd)")
            db.execute("INSERT INTO threads VALUES ('demo',0,?,?)", (str(log), str(bridge.ROOT)))
        tail = bridge.ActivityTail("demo")
        remote = base64.b64decode(tail.poll())
        if tail.poll() or b"PRIVATE_FIXTURE" in remote:
            raise ValueError("SSH replay leaked private fields or duplicated events")
        with log.open("a") as f:
            def emit(pid, kind, **fields):
                f.write(json.dumps(dict(type="response_item", timestamp="2026-01-01T01:00:00.000Z",
                                        payload=dict(type=kind, call_id="test"+pid, **fields)))+"\n")
            for pid in ("71", "72"):
                emit(pid, "custom_tool_call", name="exec", input="text(await tools.exec_command({cmd:'echo demo'}))")
                emit(pid, "custom_tool_call_output", output=[dict(text=json.dumps(dict(chunk_id=pid, session_id=int(pid), output=pid)))])
            f.write(json.dumps(dict(type="event_msg", payload=dict(type="item_completed",
                              item=dict(type="CommandExecution", id="completed", command="echo demo",
                                        process_id="72", exit_code=0, aggregated_output="ok"))))+"\n")
        (out / "dual.fixture").write_bytes(base64.b64decode(tail.poll()))
        with log.open("a") as f:
            for event in ["task_started", "turn_failed"]:
                f.write(json.dumps(dict(type="event_msg", timestamp="2026-01-01T00:00:00Z",
                                        payload=dict(type=event, turn_id="bad"))) + "\n")
                f.flush()
                assert bool(bridge.context_at("demo", 1800000000)) == (event == "task_started")
    (out / "local.fixture").write_bytes(local)
    (out / "ssh.fixture").write_bytes(remote)


if __name__ == "__main__":
    generate()

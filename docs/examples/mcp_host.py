#!/usr/bin/env python3
"""An example host for Otto's MCP server: a model behind an OpenAI-style chat endpoint does a task with Otto's tools.

  python3 mcp_host.py --model <name> [--endpoint http://127.0.0.1:8080/v1] [--pictures] [--otto otto]
      [--max-turns 30] [--extra '<json merged into each request>'] "<the task>"

The API key, if the endpoint wants one, comes from OPENAI_API_KEY. The model has to support tool
calling. Without --pictures it isn't offered `see`, for a model that can't take images.

One `otto mcp` process serves the whole task. Its instructions become the system prompt and its tools
the model's; each call the model makes is passed on, and what comes back is given to the model as it
is, pictures as a message of their own. The model finishes by answering without a call: the answer is
printed and the script exits 0. Any other ending exits 1.
"""
import argparse
import json
import os
import subprocess
import sys
import urllib.error
import urllib.request


def parse_arguments():
    """Reads the command line."""
    parser = argparse.ArgumentParser(description="Let a model do a task with Otto's MCP tools.")
    parser.add_argument("task")
    parser.add_argument("--endpoint", default="http://127.0.0.1:8080/v1")
    parser.add_argument("--model", required=True)
    parser.add_argument("--pictures", action="store_true")
    parser.add_argument("--otto", default="otto")
    parser.add_argument("--max-turns", type=int, default=30)
    parser.add_argument("--extra", default="{}", help="JSON merged into each chat request")
    return parser.parse_args()


class Otto:
    """One `otto mcp` process, spoken to in JSON-RPC, one message a line."""

    def __init__(self, command, pictures):
        """Starts the server, says hello and keeps its instructions and its tools."""
        try:
            self.process = subprocess.Popen(
                [command, "mcp"] + ([] if pictures else ["--no-pictures"]), stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
            )
        except OSError as error:
            sys.exit("Couldn't start %s: give --otto. (%s)" % (command, error))
        self.last = 0
        hello = {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "mcp_host", "version": "1"}}
        self.instructions = self.ask("initialize", hello)["instructions"]
        self.write({"method": "notifications/initialized"})
        self.tools = self.ask("tools/list", {})["tools"]

    def write(self, message):
        """Sends one message."""
        self.process.stdin.write(json.dumps({"jsonrpc": "2.0", **message}) + "\n")
        self.process.stdin.flush()

    def ask(self, method, params):
        """Sends a request and returns its result."""
        self.last += 1
        self.write({"id": self.last, "method": method, "params": params})
        for line in self.process.stdout:
            reply = json.loads(line)
            if reply.get("id") == self.last:
                if "error" in reply:
                    sys.exit("otto mcp refused %s: %s" % (method, reply["error"]["message"]))
                return reply["result"]
        sys.exit("otto mcp ended; anything it said is above.")

    def call(self, name, arguments):
        """Calls a tool and returns its text and its pictures, as data URLs."""
        content = self.ask("tools/call", {"name": name, "arguments": arguments})["content"]
        texts = [part["text"] for part in content if part["type"] == "text"]
        pictures = ["data:%s;base64,%s" % (part["mimeType"], part["data"]) for part in content if part["type"] == "image"]
        return "\n".join(texts), pictures

    def stop(self):
        """Closes the server's input, which ends it."""
        self.process.stdin.close()
        self.process.wait()


def as_functions(tools):
    """MCP tools as the chat API takes them."""
    return [
        {"type": "function", "function": {"name": tool["name"], "description": tool["description"], "parameters": tool["inputSchema"]}}
        for tool in tools
    ]


def next_message(args, messages, functions):
    """Asks the model for its next message."""
    body = {"model": args.model, "messages": messages, "tools": functions, "stream": False}
    body.update(json.loads(args.extra))
    headers = {"Content-Type": "application/json"}
    if os.environ.get("OPENAI_API_KEY"):
        headers["Authorization"] = "Bearer " + os.environ["OPENAI_API_KEY"]
    request = urllib.request.Request(args.endpoint.rstrip("/") + "/chat/completions", data=json.dumps(body).encode(), headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=600) as response:
            return json.load(response)["choices"][0]["message"]
    except urllib.error.HTTPError as error:
        sys.exit(refusal(error))
    except urllib.error.URLError as error:
        sys.exit("Nothing answers at %s: give --endpoint. (%s)" % (args.endpoint, error.reason))


def refusal(error):
    """Says in one line why the endpoint answered with an HTTP error."""
    if error.code in (401, 403):
        has_key = os.environ.get("OPENAI_API_KEY")
        return "The endpoint refused the key in OPENAI_API_KEY." if has_key else "The endpoint wants a key: set OPENAI_API_KEY."
    return "The endpoint answered %d: %s" % (error.code, error.read().decode(errors="replace")[:300])


def show(mark, text):
    """Prints what was called or answered for someone watching."""
    for line in text.splitlines():
        print("%s %s" % (mark, line), flush=True)


def run_call(otto, call):
    """Runs one call of the model's; returns the message that answers it and the pictures that came."""
    function = call["function"]
    try:
        arguments = json.loads(function["arguments"] or "{}")
    except json.JSONDecodeError as error:
        text, pictures = "! The arguments aren't JSON: %s" % error, []
    else:
        show(">", "%s %s" % (function["name"], json.dumps(arguments, ensure_ascii=False)))
        text, pictures = otto.call(function["name"], arguments)
    show(" ", text)
    return {"role": "tool", "tool_call_id": call["id"], "content": text}, pictures


def do_task(args, otto):
    """Runs the model's calls until it answers without one; returns the answer, or None."""
    messages = [{"role": "system", "content": otto.instructions}, {"role": "user", "content": args.task}]
    functions = as_functions(otto.tools)
    for _ in range(args.max_turns):
        message = next_message(args, messages, functions)
        calls = message.get("tool_calls")
        if not calls:
            return (message.get("content") or "").strip()
        messages.append({"role": "assistant", "content": message.get("content"), "tool_calls": calls})
        shown = []
        for call in calls:
            answer, pictures = run_call(otto, call)
            messages.append(answer)
            shown += pictures
        if shown:
            images = [{"type": "image_url", "image_url": {"url": url}} for url in shown]
            messages.append({"role": "user", "content": [{"type": "text", "text": "The pictures those calls gave, in order:"}] + images})
    print("The model used up its %d turns." % args.max_turns)
    return None


def main():
    """Does the task and exits 0 when the model finished it."""
    args = parse_arguments()
    otto = Otto(args.otto, args.pictures)
    try:
        answer = do_task(args, otto)
    finally:
        otto.stop()
    if not answer:
        sys.exit(1)
    print("Answer: " + answer)


if __name__ == "__main__":
    main()

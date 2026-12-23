#!/usr/bin/env python3
"""An example host loop for `otto live`: a model behind an OpenAI-style chat endpoint does a task in one app window.

  python3 live_host.py --app <app> [--window <title or id>] [--endpoint http://127.0.0.1:8080/v1]
      --model <name> [--pictures] [--picture-size N] [--otto otto] [--max-turns 30]
      [--extra '<json merged into each request>'] "<the task>"

The API key, if the endpoint wants one, comes from OPENAI_API_KEY. The app must be running with
a window before this starts (`otto launch <app>`).

One `otto live` process serves the whole task, since starting one per command gives the speed back.
The model is stopped at its first newline, so it writes one command and sees that command's reply
before it writes the next. Lines starting with `~` are changes that landed after an earlier reply;
they are passed on to the model with the reply they came before. The model finishes by writing
`done <answer>`, which is printed, and the script exits 0; any other ending exits 1.
"""
import argparse
import json
import os
import subprocess
import sys
import urllib.error
import urllib.request

FINISH = "When the task is finished, write: done <your answer>. Write it only after you have seen the replies you need."


def parse_arguments():
    """Reads the command line."""
    parser = argparse.ArgumentParser(description="Let a model do a task in one app window through otto live.")
    parser.add_argument("task")
    parser.add_argument("--app", required=True)
    parser.add_argument("--window")
    parser.add_argument("--endpoint", default="http://127.0.0.1:8080/v1")
    parser.add_argument("--model", required=True)
    parser.add_argument("--pictures", action="store_true")
    parser.add_argument("--picture-size", type=int)
    parser.add_argument("--otto", default="otto")
    parser.add_argument("--max-turns", type=int, default=30)
    parser.add_argument("--extra", default="{}", help="JSON merged into each chat request")
    return parser.parse_args()


def system_prompt(args):
    """Returns otto's prompt for live mode with the sentence on how to finish."""
    command = [args.otto, "live", "--describe"] + (["--pictures"] if args.pictures else [])
    try:
        described = subprocess.run(command, stdout=subprocess.PIPE, text=True, check=True).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        sys.exit("Couldn't run %s live --describe: give --otto." % args.otto)
    return described + "\n" + FINISH


def start_otto(args):
    """Starts the one `otto live` process the task runs in; its stderr goes to the terminal."""
    command = [args.otto, "live", "-a", args.app]
    if args.window:
        command += ["-w", args.window]
    if args.pictures:
        command += ["--inline-pictures"]
        if args.picture_size:
            command += ["--picture-size", str(args.picture_size)]
    return subprocess.Popen(command, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True, bufsize=1)


def next_line(args, messages):
    """Asks the model for its next line, stopped at the first newline."""
    body = {"model": args.model, "messages": messages, "stop": ["\n"], "max_tokens": 200, "stream": False}
    body.update(json.loads(args.extra))
    headers = {"Content-Type": "application/json"}
    if os.environ.get("OPENAI_API_KEY"):
        headers["Authorization"] = "Bearer " + os.environ["OPENAI_API_KEY"]
    request = urllib.request.Request(args.endpoint.rstrip("/") + "/chat/completions",
                                     data=json.dumps(body).encode(), headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=600) as response:
            answer = json.load(response)
    except urllib.error.HTTPError as error:
        sys.exit(refusal(error))
    except urllib.error.URLError as error:
        sys.exit("Nothing answers at %s: give --endpoint. (%s)" % (args.endpoint, error.reason))
    return (answer["choices"][0]["message"].get("content") or "").strip()


def refusal(error):
    """Says in one line why the endpoint answered with an HTTP error."""
    if error.code in (401, 403):
        has_key = os.environ.get("OPENAI_API_KEY")
        return "The endpoint refused the key in OPENAI_API_KEY." if has_key else "The endpoint wants a key: set OPENAI_API_KEY."
    return "The endpoint answered %d: %s" % (error.code, error.read().decode(errors="replace")[:300])


def run_command(otto, command):
    """Sends one command to otto and returns the lines that came back, ending with its reply, or None if otto ended."""
    try:
        otto.stdin.write(command + "\n")
        otto.stdin.flush()
    except BrokenPipeError:
        return None
    lines = []
    while True:
        line = otto.stdout.readline()
        if not line:
            return None
        lines.append(line.rstrip("\n"))
        if line.startswith(("=", "!")):
            return lines


def without_picture(line):
    """Splits a picture reply into the text the model reads and the data URL to attach."""
    if not line.startswith("= picture data:"):
        return line, None
    url, size = line[len("= picture "):].rsplit(" ", 1)
    return "= picture %s (attached)" % size, url


def user_message(lines):
    """Turns otto's lines into the next user message, with any pictures attached as images."""
    texts, urls = [], []
    for line in lines:
        text, url = without_picture(line)
        texts.append(text)
        if url:
            urls.append(url)
    if not urls:
        return {"role": "user", "content": "\n".join(texts)}
    images = [{"type": "image_url", "image_url": {"url": url}} for url in urls]
    return {"role": "user", "content": [{"type": "text", "text": "\n".join(texts)}] + images}


def show(message):
    """Prints a message's text for someone watching."""
    content = message["content"]
    if isinstance(content, list):
        content = content[0]["text"]
    for line in content.splitlines():
        print("  " + line, flush=True)


def do_task(args, otto, prompt):
    """Runs the model's lines through otto until it writes done; returns the answer, or None."""
    messages = [{"role": "system", "content": prompt}, {"role": "user", "content": args.task}]
    for _ in range(args.max_turns):
        line = next_line(args, messages)
        if not line:
            print("The model wrote an empty line.")
            return None
        print("> " + line, flush=True)
        messages.append({"role": "assistant", "content": line})
        if line.startswith("done"):
            return line[len("done"):].strip()
        lines = run_command(otto, line)
        if lines is None:
            print("otto live ended; anything it said is above.")
            return None
        reply = user_message(lines)
        show(reply)
        messages.append(reply)
    print("The model used up its %d turns." % args.max_turns)
    return None


def stop_otto(otto):
    """Closes otto's input, which ends the session, and waits for it to exit."""
    try:
        otto.stdin.close()
    except BrokenPipeError:
        pass
    otto.wait()


def main():
    """Does the task and exits 0 when the model finished it."""
    args = parse_arguments()
    prompt = system_prompt(args)
    otto = start_otto(args)
    try:
        answer = do_task(args, otto, prompt)
    finally:
        stop_otto(otto)
    if answer is None:
        sys.exit(1)
    print("Answer: " + answer)


if __name__ == "__main__":
    main()

"""The two tools an agent program gets when it does a whole task for Milo (../antigravity.py): look at the screen, act on it.

Started by that program for one task (`python -m freefall.mcp.hands`). It only passes calls on to the running brain,
which checks the task's key and puts every line through its own safety gate; without a brain it does nothing.
"""

import os

from mcp.server.fastmcp import FastMCP
from mcp.types import ImageContent, TextContent

from . import Bridge


def build(bridge: Bridge, key: str) -> FastMCP:
    server = FastMCP("milo")

    async def ask(op, **args):
        answer = await bridge.ask(op, key=key, **args)
        if answer is None:
            raise ValueError("Milo is not running any more. Stop here.")
        seen = answer["value"]
        return [TextContent(type="text", text=seen["text"]), ImageContent(type="image", data=seen["jpeg"], mimeType="image/jpeg")]

    @server.tool()
    async def look():
        """The user's screen now: a picture, and the controls of the app in front."""
        return await ask("hands_look")

    @server.tool()
    async def act(lines: list[str]):
        """Run Milo command lines on the user's computer, in order, one command per string. Returns what each did and the screen after them."""
        return await ask("hands_act", lines=lines)

    return server


if __name__ == "__main__":
    build(Bridge(), os.environ["MILO_HANDS_KEY"]).run()

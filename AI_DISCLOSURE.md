# AI disclosure

## What the AI did

Almost all of this mod was written by an AI: Claude Sonnet, a large language model from Anthropic, working through Claude Code. That covers the code, the tests and the documentation. The author wrote very little of the code directly.

## What the author did

- Defined the requirements: what the mod should build, how its blueprints should behave and what its options should be.
- Came up with the high-level development roadmap (the "Road to 1.0" in the [README](README.md)).
- Set the coding standards and expectations for the agent, which are kept in [.agents/](.agents/).
- Decided the format in which the tests are written, and chose [Factorio Test](https://github.com/GlassBricks/FactorioTest) as the framework for the tests that run in the game.
- Tested the mod in the game and reported what did not work.
- Reviewed parts of the code by hand at some points.
- Drew the shortcut icons without AI.

## What was not done

The author has not read through the diff of every change. Once the standards and expectations were laid out, the agent's work was trusted, and checked mostly by the project's tests and by playing the mod.

## What checks the code

The mod has a test suite that runs outside the game (`busted`) and one that runs inside the game (Factorio Test). See [DEVELOPMENT.md](DEVELOPMENT.md). Passing tests are not a guarantee: the code may contain bugs that no test covers, and some features have been checked only by tests and not yet seen in the game.

## About this disclosure

This disclosure was written by AI (Claude), from the author's description of how the project was made. The content is the author's; the wording is the AI's.

Scratch: measures Kivy's Windows GL backends (glew, sdl3, angle_sdl3) on GitHub-hosted runners.

The workflow builds kivy/kivy master, then runs d4/run.py (startup, example screenshots, fps) and d4/runtests.py (test suite) per backend on windows-2025 and windows-11-arm. Results are uploaded as artifacts.

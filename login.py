from playwright.sync_api import sync_playwright
from pathlib import Path

PROFILE = str(
    Path.home()
    / "Library"
    / "Application Support"
    / "PostInX"
    / "browser-profile"
)

with sync_playwright() as p:
    ctx = p.chromium.launch_persistent_context(
        PROFILE,
        headless=False,
        viewport={"width": 1280, "height": 900},
        args=["--disable-blink-features=AutomationControlled"],
    )
    page = ctx.pages[0] if ctx.pages else ctx.new_page()
    page.goto("https://x.com/login")
    print("Log in manually, then press Enter here...")
    input()
    ctx.close()

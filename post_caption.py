#!/usr/bin/env python3
"""Post a text caption to X via Playwright using a persistent browser profile.

Usage:
    python post_caption.py --caption "hello world"
    python post_caption.py --caption "hello world" --dry-run
    python post_caption.py --caption "hello world" --headless

Output:
    JSON object on stdout: {"success": bool, "status_url": str|null, "error": str|null, ...}
    Exit code 0 on success, 2 on declared failure, 1 on exception.
"""
import argparse
import json
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright, TimeoutError as PWTimeout, Page

X_COMPOSE_URL = "https://x.com/compose/post"
DEFAULT_PROFILE = str(Path.home() / "Library" / "Application Support" / "PostInX" / "browser-profile")

DISMISS_LABELS = [
    "Got it",
    "Dismiss",
    "Continue",
    "Yes, that's correct",
    "Not now",
    "Maybe later",
]


def dismiss_overlays(page: Page) -> None:
    for label in DISMISS_LABELS:
        try:
            btn = page.get_by_role("button", name=label, exact=True).first
            if btn.is_visible(timeout=300):
                btn.click(timeout=2000)
                page.wait_for_timeout(400)
        except Exception:
            pass


def extract_status_url(page: Page, caption: str, handle: str | None) -> str | None:
    snippet = (caption or "").strip()[:30]
    try:
        if snippet:
            time_el = page.locator(
                f'article:has-text("{snippet}") a[href*="/status/"] time'
            ).first
        elif handle:
            time_el = page.locator(
                f'article a[href*="/{handle}/status/"] time'
            ).first
        else:
            return None
        href = time_el.evaluate("el => el.closest('a').getAttribute('href')")
        return f"https://x.com{href}" if href else None
    except Exception:
        return None


def post_thread(
    tweets: list[str],
    user_data_dir: str,
    headless: bool,
    dry_run: bool = False,
    media: list[str] | None = None,
) -> dict:
    if not tweets or not tweets[0].strip():
        return {"success": False, "error": "empty_thread"}

    with sync_playwright() as p:
        ctx = p.chromium.launch_persistent_context(
            user_data_dir=user_data_dir,
            headless=headless,
            viewport={"width": 1280, "height": 900},
            args=["--disable-blink-features=AutomationControlled"],
        )
        try:
            page = ctx.pages[0] if ctx.pages else ctx.new_page()
            page.goto(X_COMPOSE_URL, wait_until="domcontentloaded", timeout=30_000)
            page.wait_for_timeout(1500)

            if "/login" in page.url or "/onboarding" in page.url:
                return {
                    "success": False,
                    "error": "not_logged_in",
                    "message": f"Redirected to {page.url}. Log in interactively first.",
                }

            dismiss_overlays(page)

            modal = page.locator('div[role="dialog"][aria-labelledby]')
            modal.first.wait_for(state="visible", timeout=15_000)

            # Type first tweet
            textbox_0 = modal.locator('[data-testid="tweetTextarea_0"]')
            textbox_0.click()
            textbox_0.fill(tweets[0])

            # Attach media to first tweet only (if any)
            if media:
                for filepath in media:
                    file_input = modal.locator('input[type="file"]')
                    file_input.set_input_files(filepath)
                    filename = Path(filepath).name
                    for _ in range(60):
                        try:
                            ready = modal.locator(f'text="{filename}: Ready"').first
                            if ready.is_visible(timeout=500):
                                break
                        except Exception:
                            pass
                        page.wait_for_timeout(500)

            dismiss_overlays(page)

            # Add subsequent tweets
            for i, tweet_text in enumerate(tweets[1:], start=1):
                # Click the "Add post" button to add next tweet in thread
                add_btn = modal.locator('[data-testid="addButton"]').first
                try:
                    add_btn.wait_for(state="visible", timeout=5_000)
                    add_btn.click()
                except PWTimeout:
                    # Fallback: try aria-label pattern
                    add_btn_alt = modal.get_by_role("button", name="Add post").first
                    add_btn_alt.click(timeout=5_000)

                page.wait_for_timeout(500)

                textbox_n = modal.locator(f'[data-testid="tweetTextarea_{i}"]')
                textbox_n.wait_for(state="visible", timeout=5_000)
                textbox_n.click()
                textbox_n.fill(tweet_text)

            # Click Post all
            post_btn = modal.locator('button[data-testid="tweetButton"]').first
            post_btn.wait_for(state="visible", timeout=10_000)
            for _ in range(20):
                if post_btn.is_enabled():
                    break
                page.wait_for_timeout(250)

            if dry_run:
                return {
                    "success": True,
                    "dry_run": True,
                    "ready_to_post": post_btn.is_enabled(),
                    "tweet_count": len(tweets),
                }

            post_btn.click()

            try:
                page.wait_for_url("**/home", timeout=30_000)
            except PWTimeout:
                if "/compose" in page.url:
                    return {
                        "success": False,
                        "error": "post_did_not_submit",
                        "url": page.url,
                    }

            page.wait_for_timeout(2000)
            handle = None
            try:
                href = page.locator('a[aria-label="Profile"]').first.get_attribute("href")
                if href:
                    handle = href.strip("/").split("/")[0]
            except Exception:
                pass

            status_url = extract_status_url(page, tweets[0], handle)
            return {
                "success": True,
                "status_url": status_url,
                "handle": handle,
                "tweet_count": len(tweets),
            }
        finally:
            ctx.close()


def post_caption(
    caption: str,
    user_data_dir: str,
    headless: bool,
    dry_run: bool = False,
    media: list[str] | None = None,
) -> dict:
    if not caption.strip():
        return {"success": False, "error": "empty_caption"}

    with sync_playwright() as p:
        ctx = p.chromium.launch_persistent_context(
            user_data_dir=user_data_dir,
            headless=headless,
            viewport={"width": 1280, "height": 900},
            args=["--disable-blink-features=AutomationControlled"],
        )
        try:
            page = ctx.pages[0] if ctx.pages else ctx.new_page()
            page.goto(X_COMPOSE_URL, wait_until="domcontentloaded", timeout=30_000)
            page.wait_for_timeout(1500)

            if "/login" in page.url or "/onboarding" in page.url:
                return {
                    "success": False,
                    "error": "not_logged_in",
                    "message": f"Redirected to {page.url}. Log in interactively first.",
                }

            dismiss_overlays(page)

            modal = page.locator('div[role="dialog"][aria-labelledby]')
            modal.first.wait_for(state="visible", timeout=15_000)

            textbox = modal.locator('[data-testid="tweetTextarea_0"]')
            textbox.click()
            textbox.fill(caption)

            dismiss_overlays(page)

            if media:
                for filepath in media:
                    add_media_btn = modal.get_by_role("button", name="Add photos or video").first
                    add_media_btn.wait_for(state="visible", timeout=5_000)
                    file_input = modal.locator('input[type="file"]')
                    file_input.set_input_files(filepath)
                    filename = Path(filepath).name
                    for _ in range(60):
                        ready = modal.locator(f'text="{filename}: Ready"').first
                        try:
                            if ready.is_visible(timeout=500):
                                break
                        except Exception:
                            pass
                        page.wait_for_timeout(500)

            post_btn = modal.locator('button[data-testid="tweetButton"]').first
            post_btn.wait_for(state="visible", timeout=10_000)
            for _ in range(20):
                if post_btn.is_enabled():
                    break
                page.wait_for_timeout(250)

            if dry_run:
                return {
                    "success": True,
                    "dry_run": True,
                    "ready_to_post": post_btn.is_enabled(),
                    "caption": caption,
                }

            post_btn.click()

            try:
                page.wait_for_url("**/home", timeout=30_000)
            except PWTimeout:
                if "/compose" in page.url:
                    return {
                        "success": False,
                        "error": "post_did_not_submit",
                        "url": page.url,
                    }

            page.wait_for_timeout(2000)
            handle = None
            try:
                href = page.locator('a[aria-label="Profile"]').first.get_attribute("href")
                if href:
                    handle = href.strip("/").split("/")[0]
            except Exception:
                pass

            status_url = extract_status_url(page, caption, handle)
            return {
                "success": True,
                "status_url": status_url,
                "handle": handle,
                "caption": caption,
            }
        finally:
            ctx.close()


def resolve_profile(explicit: str | None) -> str:
    if explicit:
        return explicit
    profile = Path(DEFAULT_PROFILE)
    profile.mkdir(parents=True, exist_ok=True)
    return str(profile)


def main() -> int:
    ap = argparse.ArgumentParser(description="Post a text caption to X via Playwright")
    ap.add_argument("--caption", default="", help="Post caption text (single post mode)")
    ap.add_argument("--thread", default="", help="JSON array of tweet strings (thread mode)")
    ap.add_argument(
        "--user-data-dir",
        default=None,
        help=f"Persistent browser profile dir (default: {DEFAULT_PROFILE})",
    )
    ap.add_argument("--headless", action="store_true", help="Run without visible window")
    ap.add_argument("--dry-run", action="store_true", help="Stop before clicking Post")
    ap.add_argument("--media", nargs="*", default=[], help="File paths of images/videos to attach")
    args = ap.parse_args()

    profile = resolve_profile(args.user_data_dir)

    try:
        if args.thread:
            tweets = json.loads(args.thread)
            if not isinstance(tweets, list) or not tweets:
                print(json.dumps({"success": False, "error": "invalid_thread", "message": "--thread must be a JSON array of strings"}))
                return 2
            result = post_thread(
                tweets=tweets,
                user_data_dir=profile,
                headless=args.headless,
                dry_run=args.dry_run,
                media=args.media or None,
            )
        else:
            if not args.caption:
                print(json.dumps({"success": False, "error": "empty_caption", "message": "Provide --caption or --thread"}))
                return 2
            result = post_caption(
                caption=args.caption,
                user_data_dir=profile,
                headless=args.headless,
                dry_run=args.dry_run,
                media=args.media or None,
            )
        print(json.dumps(result, ensure_ascii=False))
        return 0 if result.get("success") else 2
    except Exception as exc:
        print(json.dumps({"success": False, "error": "exception", "message": str(exc)}))
        return 1


if __name__ == "__main__":
    sys.exit(main())

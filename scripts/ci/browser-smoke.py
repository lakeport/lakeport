"""Read-only startup and navigation checks for the public Lakeport deployments."""

import argparse
from pathlib import Path
from urllib.parse import urlparse

from selenium import webdriver
from selenium.common.exceptions import WebDriverException
from selenium.webdriver.common.by import By
from selenium.webdriver.support.ui import WebDriverWait


BROWSERS = {
    "chrome": (webdriver.Chrome, webdriver.ChromeOptions, "--headless=new"),
    "edge": (webdriver.Edge, webdriver.EdgeOptions, "--headless=new"),
    "firefox": (webdriver.Firefox, webdriver.FirefoxOptions, "-headless"),
    "safari": (webdriver.Safari, webdriver.SafariOptions, None),
}


def open_browser(browser, device_type):
    launch, options_type, headless = BROWSERS[browser]
    options = options_type()
    if device_type in ("iPhone", "iPad"):
        options.set_capability("platformName", "iOS")
        options.set_capability("safari:useSimulator", True)
        options.set_capability("safari:deviceType", device_type)
    elif device_type == "android":
        options.set_capability("platformName", "Android")
        options.set_capability("appium:automationName", "UiAutomator2")
        options.add_argument("--no-first-run")
        return webdriver.Remote("http://127.0.0.1:4723", options=options)
    elif headless:
        options.add_argument(headless)
    return launch(options=options)


def wait_for_app(driver, app):
    def ready(browser):
        state = browser.execute_script("""
            const status = document.getElementById('lakeport-status');
            const session = window.__LAKEPORT__;
            return {
                error: status?.dataset.state === 'error' ? status.textContent : null,
                ready: !!session?.renderer && !session.terminal && status?.hidden === true
            };
        """)
        if state["error"]:
            raise AssertionError(f"{app} reported startup failure: {state['error']}")
        return state["ready"]

    WebDriverWait(driver, 30).until(ready, f"{app} did not start its Wasm session")


def check_lakeport(driver):
    driver.get("https://lakeport.dev/")
    wait_for_app(driver, "Lakeport")
    driver.execute_script("window.smokeSession = window.__LAKEPORT__")
    driver.find_element(By.LINK_TEXT, "Read the docs").click()
    WebDriverWait(driver, 20).until(
        lambda browser: urlparse(browser.current_url).path == "/docs/introduction"
        and browser.execute_script("""
            return window.__LAKEPORT__ === window.smokeSession
                && window.__LAKEPORT__.currentUrl() === '/docs/introduction';
        """),
        "Lakeport did not navigate to the docs in the hydrated Wasm session",
    )


def check_harbor(driver):
    driver.get("https://harbor.lakeport.dev/")
    wait_for_app(driver, "Harbor")
    handle = WebDriverWait(driver, 20).until(
        lambda browser: browser.find_element(By.CSS_SELECTOR, ".join-input[placeholder='Your handle']")
    )
    if not handle.is_displayed() or urlparse(driver.current_url).path != "/join":
        raise AssertionError("Harbor did not present the signed-out account form")
    if driver.execute_script("return matchMedia('(hover: none)').matches"):
        if driver.execute_script("return parseFloat(getComputedStyle(arguments[0]).fontSize)", handle) < 16:
            raise AssertionError("Harbor's touch sign-in field is smaller than 16px")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--browser", required=True, choices=BROWSERS)
    parser.add_argument("--device-type", choices=("iPhone", "iPad", "android"))
    parser.add_argument("--evidence", type=Path, required=True)
    args = parser.parse_args()
    if args.device_type and args.browser != ("chrome" if args.device_type == "android" else "safari"):
        parser.error("Use Chrome for Android or Safari for an iPhone or iPad simulator")

    args.evidence.mkdir(parents=True, exist_ok=True)
    driver = None
    try:
        driver = open_browser(args.browser, args.device_type)
        caps = driver.capabilities
        identity = f"{caps.get('browserName')} {caps.get('browserVersion')} ({caps.get('platformName')})"
        if args.device_type:
            identity += f" on {args.device_type} (simulated)"
        (args.evidence / "browser.txt").write_text(identity + "\n", encoding="utf-8")
        print(identity, flush=True)
        driver.set_page_load_timeout(45)
        for label, probe in (("lakeport", check_lakeport), ("harbor", check_harbor)):
            probe(driver)
            driver.save_screenshot(str(args.evidence / f"{label}.png"))
            print(f"{label} passed", flush=True)
    except Exception:
        if driver:
            try:
                driver.save_screenshot(str(args.evidence / "failure.png"))
            except WebDriverException:
                pass
        raise
    finally:
        if driver:
            try:
                driver.quit()
            except WebDriverException:
                raise SystemExit("Browser session could not be closed") from None


if __name__ == "__main__":
    main()

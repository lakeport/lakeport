"""Read-only startup and navigation checks for the public Lakeport deployments."""

import argparse
import os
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


def open_browser(browser, device, os_version):
    launch, options_type, headless = BROWSERS["safari" if browser == "chromium" else browser]
    options = options_type()
    if device:
        options.set_capability("browserName", browser)
        options.set_capability("bstack:options", {
            "userName": os.environ["BROWSERSTACK_USERNAME"],
            "accessKey": os.environ["BROWSERSTACK_ACCESS_KEY"],
            "deviceName": device,
            "osVersion": os_version,
            "realMobile": True,
            "projectName": "Lakeport browser smoke",
            "sessionName": f"{browser} on {device} {os_version}",
        })
        return webdriver.Remote("https://hub-cloud.browserstack.com/wd/hub", options=options)
    if headless:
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
    parser.add_argument("--browser", required=True, choices=[*BROWSERS, "chromium"])
    parser.add_argument("--device")
    parser.add_argument("--os-version")
    parser.add_argument("--evidence", type=Path, required=True)
    args = parser.parse_args()
    if bool(args.device) != bool(args.os_version):
        parser.error("--device and --os-version must be supplied together")
    if args.browser == "chromium" and not args.device:
        parser.error("The Chromium configuration requires a BrowserStack iOS device")

    args.evidence.mkdir(parents=True, exist_ok=True)
    driver = None
    try:
        driver = open_browser(args.browser, args.device, args.os_version)
        caps = driver.capabilities
        identity = f"{caps.get('browserName')} {caps.get('browserVersion')} ({caps.get('platformName')})"
        if args.device:
            identity += f" on requested device {args.device} {args.os_version}"
        (args.evidence / "browser.txt").write_text(identity + "\n", encoding="utf-8")
        print(identity, flush=True)
        driver.set_page_load_timeout(45)
        for label, probe in (("lakeport", check_lakeport), ("harbor", check_harbor)):
            probe(driver)
            driver.save_screenshot(str(args.evidence / f"{label}.png"))
            print(f"{label} passed", flush=True)
    except Exception as error:
        if driver:
            try:
                driver.save_screenshot(str(args.evidence / "failure.png"))
            except WebDriverException:
                pass
        # Remote driver errors can contain session parameters. Never print those.
        if args.device and not isinstance(error, AssertionError):
            raise SystemExit(f"BrowserStack {args.browser} on {args.device} failed ({type(error).__name__})") from None
        raise
    finally:
        if driver:
            try:
                driver.quit()
            except WebDriverException:
                raise SystemExit("Browser session could not be closed") from None


if __name__ == "__main__":
    main()

// user.js for the Snowflake-only profile. Copied into every new profile by
// snowflake.sh / snowflake.ps1 (separate-Firefox modes). Every pref below exists in Firefox 160 (checked
// against the 160.0 omni.ja / libxul; see doc/FINDINGS.md).
//
// Based on arkenfox themes, but this profile only ever loads the Snowflake
// badge page, so most of these are defence in depth. Deliberate deviations
// from arkenfox are marked DEVIATION.
//
// Prefs that must not be changed are locked in lib/policies.json instead
// (WebRTC on, timer throttling off, proxy_only_if_behind_proxy off).

// --- Telemetry, studies, crash reports -----------------------------------
user_pref("datareporting.healthreport.uploadEnabled", false);
user_pref("datareporting.policy.dataSubmissionEnabled", false);
user_pref("toolkit.telemetry.enabled", false);
user_pref("toolkit.telemetry.unified", false);
user_pref("app.normandy.enabled", false);
user_pref("app.shield.optoutstudies.enabled", false);
user_pref("breakpad.reportURL", "");
user_pref("browser.tabs.crashReporting.sendReport", false);
user_pref("browser.crashReports.unsubmittedCheck.autoSubmit2", false);

// --- Background connections ------------------------------------------------
// Captive portal and connectivity checks contact Mozilla; not needed.
user_pref("network.captive-portal-service.enabled", false);
user_pref("network.connectivity-service.enabled", false);
// No prefetching or speculative connections.
user_pref("network.prefetch-next", false);
user_pref("network.dns.disablePrefetch", true);
user_pref("network.http.speculative-parallel-limit", 0);
user_pref("browser.urlbar.speculativeConnect.enabled", false);
user_pref("browser.places.speculativeConnect.enabled", false);
user_pref("browser.search.suggest.enabled", false);
// No region lookup at location.services.mozilla.com (used to pick search
// engines; the search engine is fixed to DuckDuckGo by policy anyway).
user_pref("browser.region.network.url", "");
user_pref("browser.region.update.enabled", false);

// --- Transport security ------------------------------------------------------
user_pref("dom.security.https_only_mode", true);
user_pref("network.IDN_show_punycode", true);
// Safe Browsing stays on (arkenfox keeps it on too).
user_pref("browser.safebrowsing.malware.enabled", true);

// --- Cookies and stored data ------------------------------------------------
// 5 = Total Cookie Protection. The pre-seeded consent cookie is first-party
// for embed-snowflake.torproject.org, so it is unaffected.
user_pref("network.cookie.cookieBehavior", 5);
user_pref("signon.rememberSignons", false);
user_pref("browser.formfill.enable", false);
// DEVIATION: no clear-on-shutdown. Throwaway profiles are deleted on exit;
// --keep profiles are kept on purpose.

// --- First run / UI noise -------------------------------------------------------
user_pref("browser.aboutwelcome.enabled", false);
// Windows "Would you like to pin Firefox to your taskbar?" toast: a startup
// onboarding message (PIN_FIREFOX_TASKBAR_WIN_OS_PROMPT) asks Windows to pin
// Firefox on a new profile, and every run here uses a new profile. It is
// gated on this pref (MessagingTargetingConstants WIN_OS_PIN_PROMPT_ENABLED);
// it also stops the matching silent set-default OS prompt on macOS/Windows.
// Mozilla sets it true in non-official builds. Not stopped by
// DontCheckDefaultBrowser or UserMessaging (seen on Windows 10, Firefox 161).
user_pref("browser.bypassAutoTriggerActions", true);
// Terms of Use / data-reporting first-run dialog ("Welcome to Firefox ...
// sends diagnostic and interaction data"). Mozilla-built Linux tarballs show
// it on every new profile. SkipTermsOfUse in policies.json is the primary
// switch; these make the profile skip it too (doc/FINDINGS.md, "First-run
// dialogs"). Data upload is already locked off by DisableTelemetry.
user_pref("termsofuse.bypassNotification", true);
user_pref("browser.preonboarding.enabled", false);
user_pref("datareporting.policy.dataSubmissionPolicyBypassNotification", true);
user_pref("browser.shell.checkDefaultBrowser", false);
// No "make Firefox your default browser" check on the first run either.
// (Locked off by policy DontCheckDefaultBrowser; DisableDefaultBrowserAgent
// stops the Windows default-browser agent.)
user_pref("browser.shell.skipDefaultBrowserCheckOnFirstRun", true);
// Do not offer to restore the previous session after a crash; each run
// opens only the badge URL given on the command line.
user_pref("browser.sessionstore.resume_from_crash", false);

// --- WebRTC -------------------------------------------------------------------
// DEVIATION: arkenfox restricts or disables WebRTC. Snowflake *is* WebRTC:
// media.peerconnection.enabled is locked true in policies.json, and
// ice.default_address_only / ice.no_host stay at their defaults so the
// proxy offers normal ICE candidates to clients.

// --- Fingerprinting ---------------------------------------------------------
// DEVIATION: resistFingerprinting stays off. No browsing happens here, and
// RFP clamps timers, which would disturb the badge's rate limiter pacing.
user_pref("privacy.resistFingerprinting", false);

// --- Background tabs ---------------------------------------------------------
// The Snowflake page usually sits behind the notes tab or a covered window,
// where Firefox would throttle it (doc/FINDINGS.md, "Background tabs").
// Tab unloading under low memory: on by default on Windows and macOS. It
// spares only tabs with an active WebRTC connection, so an idle Snowflake
// waiting for a client could be unloaded.
user_pref("browser.tabs.unloadOnLowMemory", false);
// Background timers: clamped to 1 s, then budget-throttled after 30 s.
// Give background tabs the foreground minimum (4 ms) and no budget limit.
user_pref("dom.min_background_timeout_value", 4);
user_pref("dom.min_background_timeout_value_without_budget_throttling", 4);
user_pref("dom.timeout.enable_budget_timer_throttling", false);

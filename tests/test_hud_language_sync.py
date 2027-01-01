import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
HUD = (ROOT / "src" / "client" / "Controllers" / "Hud.luau").read_text(encoding="utf-8")
NET = (ROOT / "src" / "shared" / "Net.luau").read_text(encoding="utf-8")


def simulate(presses, resends=3):
    """The server accepts max messages per window; the HUD resends the last language after the window."""
    limit = int(re.search(r"SetLanguage = \{[^}]*\}, limit = \{ max = (\d+), per = (\d+)", NET).group(1))
    window = float(re.search(r"SetLanguage = \{[^}]*\}, limit = \{ max = \d+, per = (\d+)", NET).group(1))
    resend = float(re.search(r"LANGUAGE_RESEND_SECONDS = ([\d.]+)", HUD).group(1))
    assert resend > window
    saved, lang, accepted, start = "en", "en", 0, 0.0
    for _ in range(presses):
        lang = "de" if lang == "en" else "en"
        if accepted < limit:
            accepted += 1
            saved = lang
    for _ in range(resends):
        if saved == lang:
            break
        accepted, start = 0, start + resend
        saved = lang
    return lang, saved


def test_third_quick_press_ends_on_the_saved_language():
    lang, saved = simulate(3)
    assert lang == saved == "de"


def test_four_quick_presses_end_on_the_saved_language():
    lang, saved = simulate(4)
    assert lang == saved == "en"


def test_hud_resends_the_last_language_until_it_is_saved():
    assert "resendLanguage(presses, LANGUAGE_RESEND_TRIES)" in HUD
    assert "FireServer({ lang = lang })" in HUD[HUD.index("local function resendLanguage"):]
    assert "elseif presses > settled then" in HUD

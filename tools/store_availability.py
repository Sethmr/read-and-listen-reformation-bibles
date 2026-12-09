"""Where are other Bible apps listed? Asks Apple's public lookup service, storefront by storefront.

  python3 -I tools/store_availability.py            # writes docs/store/territory-audit/availability.json

Reads only, sends nothing but app ids and a country code. A storefront that does not exist
answers with an error and is left out. Practice, not law: an app missing from a storefront was
either never offered there by its maker or was taken down.
"""
import json, os, subprocess, sys, time

APPS = {
    "282935706": "Bible (YouVersion, Life.Church)",
    "506512797": "Bible Gateway (HarperCollins)",
    "365547505": "Blue Letter Bible",
    "332615624": "Bible Study App (Olive Tree)",
    "336400266": "Logos Bible (Faithlife)",
    "668692393": "Bible App for Kids (Life.Church)",
    "378075859": "Bible.is (Faith Comes By Hearing)",
    "1343917374": "Dwell: Audio Bible",
    "1476558436": "Geneva Bible 1599 (Axeraan)",
    "1472850697": "Bible Offline - KJV Holy Bible",
}
CODES = """AD AE AF AG AI AL AM AO AQ AR AS AT AU AW AX AZ BA BB BD BE BF BG BH BI BJ BL BM BN BO BQ BR BS BT BV BW BY BZ
CA CC CD CF CG CH CI CK CL CM CN CO CR CU CV CW CX CY CZ DE DJ DK DM DO DZ EC EE EG EH ER ES ET FI FJ FK FM FO FR GA GB
GD GE GF GG GH GI GL GM GN GP GQ GR GS GT GU GW GY HK HM HN HR HT HU ID IE IL IM IN IO IQ IR IS IT JE JM JO JP KE KG KH
KI KM KN KP KR KW KY KZ LA LB LC LI LK LR LS LT LU LV LY MA MC MD ME MF MG MH MK ML MM MN MO MP MQ MR MS MT MU MV MW MX
MY MZ NA NC NE NF NG NI NL NO NP NR NU NZ OM PA PE PF PG PH PK PL PM PN PR PS PT PW PY QA RE RO RS RU RW SA SB SC SD SE
SG SH SI SJ SK SL SM SN SO SR SS ST SV SX SY SZ TC TD TF TG TH TJ TK TL TM TN TO TR TT TV TW TZ UA UG UM US UY UZ VA VC
VE VG VI VN VU WF WS XK YE YT ZA ZM ZW""".split()

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
out_path = os.path.join(root, "docs", "store", "territory-audit", "availability.json")
result = json.load(open(out_path)) if os.path.exists(out_path) else {"apps": APPS, "storefronts": {}, "no_storefront": []}
done = set(result["storefronts"]) | set(result["no_storefront"])
ids = ",".join(APPS)
for cc in CODES:
    if cc in done:
        continue
    for attempt in range(6):
        r = subprocess.run(["curl", "-s", "--compressed", "-m", "20", "-w", "\n%{http_code}",
                            f"https://itunes.apple.com/lookup?id={ids}&country={cc.lower()}"], capture_output=True, text=True)
        body, _, code = r.stdout.rpartition("\n")
        if code == "200":
            try:
                found = sorted(str(x["trackId"]) for x in json.loads(body)["results"])
                result["storefronts"][cc] = found
                break
            except (ValueError, KeyError):
                pass
        if code == "400":
            result["no_storefront"].append(cc)
            break
        time.sleep(15 * (attempt + 1))   # throttled or a hiccup: wait and ask again
    else:
        print("gave up on", cc, code, file=sys.stderr)
    json.dump(result, open(out_path, "w"), indent=1, sort_keys=True)
    time.sleep(1.5)
print(len(result["storefronts"]), "storefronts,", len(result["no_storefront"]), "codes with no storefront")

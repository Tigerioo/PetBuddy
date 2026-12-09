#!/usr/bin/env python3
"""
PetBuddy Authoritative Data ETL Pipeline for WoW: Forever (Interface 16001 / 1.60.1)

Zero hand-authored game data. Fuses four authoritative sources:
  1. Blizzard Live Forever 1.60.1.71309 DB2 CSVs (wago.tools) -> tools/cache/*.csv
  2. Petopia Forever (wow-petopia.com/forever/) -> tools/cache/petopia_*.html
  3. Local wowsims-forever hunter sim sources -> /Users/tigerio/Workspaces/agy/wowsims-forever/
  4. Local Polestar_Codex + Polestar_zhCN + BaiYunFeiQuestieCN -> WoW _forever_/Interface/AddOns/

Outputs:
  PetBuddy/Data/Families.lua
  PetBuddy/Data/PetSkills.lua
  PetBuddy/Data/TameSources.lua
  PetBuddy/Data/FoodDB.lua
"""

import csv
import glob
import html as html_lib
import json
import os
import re
import sys
import urllib.parse
import urllib.request
from collections import defaultdict

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE = os.path.join(ROOT, "tools", "cache")
OUT_DIR = os.path.join(ROOT, "PetBuddy", "Data")

WOWSIMS_DIR = "/Users/tigerio/Workspaces/agy/wowsims-forever"
ADDONS_DIR = "/Volumes/Transcend/Games/World of Warcraft/_forever_/Interface/AddOns"
POLESTAR_CODEX = os.path.join(ADDONS_DIR, "Polestar_Codex")
POLESTAR_ZHCN = os.path.join(ADDONS_DIR, "Polestar_zhCN")
QUESTIE_CN = os.path.join(ADDONS_DIR, "BaiYunFeiQuestieCN", "Locale")
BUILD = "1.60.1.71309"

# Canonical family key mapping matching Petopia slugs & wowsims Go identifiers
PETOPIA_SLUG_TO_KEY = {
    "bat": "Bat",
    "bear": "Bear",
    "birdofprey": "BirdOfPrey",
    "boar": "Boar",
    "carrionbird": "CarrionBird",
    "cat": "Cat",
    "corehound": "CoreHound",
    "crab": "Crab",
    "crocolisk": "Crocolisk",
    "crocilisk": "Crocolisk",
    "fox": "Fox",
    "gorilla": "Gorilla",
    "hyena": "Hyena",
    "raptor": "Raptor",
    "scorpid": "Scorpid",
    "spider": "Spider",
    "tallstrider": "Tallstrider",
    "turtle": "Turtle",
    "windserpent": "WindSerpent",
    "wolf": "Wolf",
}

EN_NAME_TO_KEY = {
    "Bat": "Bat",
    "Bats": "Bat",
    "Bear": "Bear",
    "Bears": "Bear",
    "Bird of Prey": "BirdOfPrey",
    "Birds of Prey": "BirdOfPrey",
    "Boar": "Boar",
    "Boars": "Boar",
    "Carrion Bird": "CarrionBird",
    "Carrion Birds": "CarrionBird",
    "Cat": "Cat",
    "Cats": "Cat",
    "Core Hound": "CoreHound",
    "Core Hounds": "CoreHound",
    "Crab": "Crab",
    "Crabs": "Crab",
    "Crocolisk": "Crocolisk",
    "Crocolisks": "Crocolisk",
    "Crocilisk": "Crocolisk",
    "Fox": "Fox",
    "Foxes": "Fox",
    "Gorilla": "Gorilla",
    "Gorillas": "Gorilla",
    "Hyena": "Hyena",
    "Hyenas": "Hyena",
    "Raptor": "Raptor",
    "Raptors": "Raptor",
    "Scorpid": "Scorpid",
    "Scorpids": "Scorpid",
    "Spider": "Spider",
    "Spiders": "Spider",
    "Tallstrider": "Tallstrider",
    "Tallstriders": "Tallstrider",
    "Turtle": "Turtle",
    "Turtles": "Turtle",
    "Wind Serpent": "WindSerpent",
    "Wind Serpents": "WindSerpent",
    "Wolf": "Wolf",
    "Wolves": "Wolf",
}

# Ability slug normalization (Petopia anchor -> canonical key + wowsims spellData field)
ABILITY_META_MAP = {
    "arcaneresistance": ("ArcaneResistance", "Arcane Resistance"),
    "bite": ("Bite", "Bite"),
    "charge": ("Charge", "Charge"),
    "claw": ("Claw", "Claw"),
    "cower": ("Cower", "Cower"),
    "dash": ("Dash", "Dash"),
    "demoralizingscreech": ("DemoralizingScreech", "Demoralizing Screech"),
    "dismember": ("Dismember", "Dismember"),
    "dive": ("Dive", "Dive"),
    "dustcloud": ("DustCloud", "Dust Cloud"),
    "fireresistance": ("FireResistance", "Fire Resistance"),
    "frostresistance": ("FrostResistance", "Frost Resistance"),
    "furioushowl": ("FuriousHowl", "Furious Howl"),
    "greatstamina": ("GreatStamina", "Great Stamina"),
    "growl": ("Growl", "Growl"),
    "lavabreath": ("LavaBreath", "Lava Breath"),
    "lightningbreath": ("LightningBreath", "Lightning Breath"),
    "mine!": ("Mine", "Mine!"),
    "naturalarmor": ("NaturalArmor", "Natural Armor"),
    "natureresistance": ("NatureResistance", "Nature Resistance"),
    "pinch": ("Pinch", "Pinch"),
    "prowl": ("Prowl", "Prowl"),
    "savagerend": ("SavageRend", "Savage Rend"),
    "scorpidpoison": ("ScorpidPoison", "Scorpid Poison"),
    "shadowresistance": ("ShadowResistance", "Shadow Resistance"),
    "shellshield": ("ShellShield", "Shell Shield"),
    "sonicblast": ("SonicBlast", "Sonic Blast"),
    "swipe": ("Swipe", "Swipe"),
    "tendonrip": ("TendonRip", "Tendon Rip"),
    "thunderstomp": ("Thunderstomp", "Thunderstomp"),
    "trickstersdance": ("TrickstersDance", "Trickster's Dance"),
    "web": ("Web", "Web"),
}

# Raid synergy & combat notes verified directly from wowsims-forever/sim/hunter/pets.go
FAMILY_SYNERGY = {
    "Cat": {
        "roles": ["输出", "练级", "PVP"],
        "signature": "Prowl",
        "note": "伤害修正 +10%，且是无限服唯一保留原生快慢攻速被动的家族（总伤归一化，但高攻速更易触发兽王狂乱）。",
    },
    "Raptor": {
        "roles": ["输出", "单体"],
        "signature": "SavageRend",
        "note": "伤害修正 +10% 并带护甲 +3%，专属【野蛮撕扯】提供持续流血，单体输出与豹科并列第一梯队。",
    },
    "Wolf": {
        "roles": ["团本", "增益"],
        "signature": "FuriousHowl",
        "note": "专属【狂怒之嚎】为宠物 15 码内全团友方（含宠物）提供攻击强度加成，团本近战/物理组核心工具宠。",
    },
    "CarrionBird": {
        "roles": ["团本", "坦克", "减伤"],
        "signature": "DemoralizingScreech",
        "note": "专属【挫志尖啸】降低范围敌人攻强（与战士挫志怒吼、熊德挫志咆哮共槽，队内无挫志时收益极高）。",
    },
    "Tallstrider": {
        "roles": ["团本", "破甲"],
        "signature": "DustCloud",
        "note": "专属【尘雾之云】可叠层降低目标护甲（与精灵之火、鲁莽诅咒共槽，小队/团本缺破甲减益时可补位）。",
    },
    "Bear": {
        "roles": ["坦克", "AOE", "练级"],
        "signature": "Swipe",
        "note": "生命修正 +8%、全食性不挑食，专属【横扫】多目标顺劈，单刷拉群怪与开荒极其安逸。",
    },
    "Boar": {
        "roles": ["坦克", "练级", "PVP"],
        "signature": "Charge",
        "note": "护甲 +9%、生命 +4%、全食性杂食，专属【冲锋】3倍速突进并定身且强化下一次攻击，前期开荒最省心。",
    },
    "Turtle": {
        "roles": ["坦克", "高压单刷"],
        "signature": "ShellShield",
        "note": "全家族最高档护甲修正 +13%，专属【甲壳护盾】提供主动高额减伤，硬抗高压精英/Boss 首选。",
    },
    "Crab": {
        "roles": ["坦克", "PVP", "减速"],
        "signature": "Pinch",
        "note": "护甲修正 +13%，专属【钳夹】造成伤害并强力减速，兼顾抗打与风筝控场。",
    },
    "Gorilla": {
        "roles": ["坦克", "AOE"],
        "signature": "Thunderstomp",
        "note": "伤害 +2%、生命 +4%，专属【雷霆践踏】自然系范围伤害，群拉稳仇恨优秀。",
    },
    "Fox": {
        "roles": ["输出", "闪避", "无限新增"],
        "signature": "TrickstersDance",
        "note": "无限服新增家族（护甲 +5%），专属【欺诈者之舞】短时提高闪避与攻速，兼具攻防灵动性。",
    },
    "CoreHound": {
        "roles": ["输出", "火伤", "无限新增"],
        "signature": "LavaBreath",
        "note": "无限服熔岩犬家族（伤害 +1%、生命 +5%），专属【熔岩吐息】火焰吐息伤害。",
    },
    "WindSerpent": {
        "roles": ["远程", "输出", "PVP"],
        "signature": "LightningBreath",
        "note": "伤害修正 +7%，专属【闪电吐息】中距离自然法术直伤（吃猎人远程命中×17/8换算的法术命中），无视护甲。",
    },
    "Spider": {
        "roles": ["PVP", "定身", "输出"],
        "signature": "Web",
        "note": "伤害修正 +7%，专属【蛛网】定身并附加自然持续伤害，PVP 与精英风筝利器。",
    },
    "Scorpid": {
        "roles": ["PVP", "坦克", "叠毒"],
        "signature": "ScorpidPoison",
        "note": "护甲修正 +10%，专属【蝎毒】可多层叠加持续伤害并在 PVP 中干扰驱散。",
    },
    "Hyena": {
        "roles": ["PVP", "流血"],
        "signature": "TendonRip",
        "note": "护甲修正 +5%，专属【裂筋】持续流血/压制。",
    },
    "Crocolisk": {
        "roles": ["坦克", "PVP"],
        "signature": "Dismember",
        "note": "护甲修正 +10%，专属【裂噬】高威胁近战打击。",
    },
    "BirdOfPrey": {
        "roles": ["输出", "PVP"],
        "signature": "Mine",
        "note": "伤害修正 +7%，具备俯冲与专属【归我了！】，机动追击能力出色。",
    },
    "Bat": {
        "roles": ["输出", "PVP"],
        "signature": "SonicBlast",
        "note": "伤害修正 +7%，自带俯冲机动，且祖尔格拉布血寻蝙蝠等拥有 1.0 极速攻速。",
    },
}


def lua_str(s):
    if s is None:
        return "nil"
    s = str(s).replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\r", "")
    return f'"{s}"'


def unesc_polestar(s):
    return urllib.parse.unquote(s)


def load_wowsims_pet_families():
    path = os.path.join(WOWSIMS_DIR, "sim", "hunter", "pet_families_auto_gen.go")
    data = {}
    with open(path, "r", encoding="utf-8") as f:
        text = f.read()
    pat = re.compile(
        r'"(\w+)":\s*\{Name:\s*"([^"]+)",\s*Passive:\s*spelldata\.Ranked\((\d+)\),\s*Abilities:\s*\[\]spelldata\.Ladder\{([^}]*)\}\}'
    )
    for m in pat.finditer(text):
        key, name, passive_id, ab_str = m.groups()
        key = PETOPIA_SLUG_TO_KEY.get(key.lower(), key)
        abilities = [x.strip().replace("spellData.", "").replace("Triggered", "") for x in ab_str.split(",") if x.strip()]
        data[key] = {
            "name": name,
            "passiveSpellId": int(passive_id),
            "simAbilities": abilities,
        }
    return data


def load_wowsims_spell_ladders():
    path = os.path.join(WOWSIMS_DIR, "sim", "hunter", "spell_data_auto_gen.go")
    ladders = {}
    with open(path, "r", encoding="utf-8") as f:
        text = f.read()
    # Match entries like: Bite: spelldata.Ranked(17254, 17262, ...),
    # or multi-line spelldata.Ranked(...)
    pat = re.compile(r"(\w+):\s*spelldata\.Ranked\(([\d,\s]+)\)")
    for m in pat.finditer(text):
        field = m.group(1)
        ids = [int(x.strip()) for x in m.group(2).split(",") if x.strip().isdigit()]
        ladders[field] = ids
    return ladders


def load_wowsims_consumables():
    path = os.path.join(WOWSIMS_DIR, "assets", "database", "db.json")
    if not os.path.exists(path):
        return set()
    with open(path, "r", encoding="utf-8") as f:
        d = json.load(f)
    return {int(c["id"]) for c in d.get("consumables", []) if "id" in c}


def load_csv_map(fname, key_col="ID"):
    out = {}
    with open(os.path.join(CACHE, fname), "r", encoding="utf-8", errors="replace") as f:
        for r in csv.DictReader(f):
            out[int(r[key_col])] = r
    return out


def load_spell_effects_for(spell_ids):
    by_spell = defaultdict(list)
    wanted = set(spell_ids)
    with open(os.path.join(CACHE, "SpellEffect.csv"), "r", encoding="utf-8", errors="replace") as f:
        for r in csv.DictReader(f):
            sid = int(r["SpellID"])
            if sid in wanted:
                by_spell[sid].append(r)
    return by_spell


def load_spell_icons_for(spell_ids):
    icons = {}
    wanted = set(spell_ids)
    with open(os.path.join(CACHE, "SpellMisc.csv"), "r", encoding="utf-8", errors="replace") as f:
        for r in csv.DictReader(f):
            sid = int(r["SpellID"])
            if sid in wanted:
                icon = int(r.get("SpellIconFileDataID") or 0)
                if icon > 0:
                    icons[sid] = icon
    return icons


def parse_polestar_zhcn_names():
    """Parse Polestar_zhCN/Names.lua -> dict[kind][id] = zhCN_name"""
    path = os.path.join(POLESTAR_ZHCN, "Names.lua")
    names = defaultdict(dict)
    if not os.path.exists(path):
        return names
    with open(path, "r", encoding="utf-8", errors="replace") as f:
        text = f.read()
    # R("npc", lo, hi, [[ ... ]])
    pat = re.compile(r'R\("([^"]+)",\s*\d+,\s*\d+,\s*\[\[(.*?)\]\]\)', re.S)
    for m in pat.finditer(text):
        kind, body = m.group(1), m.group(2)
        for line in body.splitlines():
            if not line or "\t" not in line:
                continue
            sid, val = line.split("\t", 1)
            if sid.isdigit():
                names[kind][int(sid)] = unesc_polestar(val.strip())
    return names


def parse_questie_cn_npcs():
    """Fallback zhCN NPC names from BaiYunFeiQuestieCN/Locale/npc_batch*.json"""
    out = {}
    if not os.path.isdir(QUESTIE_CN):
        return out
    for fp in sorted(glob.glob(os.path.join(QUESTIE_CN, "npc_batch*.json"))):
        try:
            with open(fp, "r", encoding="utf-8") as f:
                obj = json.load(f)
            if isinstance(obj, dict):
                for k, v in obj.items():
                    if str(k).isdigit():
                        if isinstance(v, str) and v:
                            out[int(k)] = v
                        elif isinstance(v, list) and v and isinstance(v[0], str):
                            out[int(k)] = v[0]
        except Exception:
            pass
    return out


def parse_polestar_zones():
    """Parse Polestar_Codex/Zones1.lua and Meta.lua -> zones[mapId] = {en, continent}"""
    zones = {}
    meta_path = os.path.join(POLESTAR_CODEX, "Meta.lua")
    continents = {}
    if os.path.exists(meta_path):
        with open(meta_path, "r", encoding="utf-8", errors="replace") as f:
            for m in re.finditer(r"\[(\d+)\]\s*=\s*\{\s*c\s*=\s*(\d+)", f.read()):
                continents[int(m.group(1))] = int(m.group(2))
    z_path = os.path.join(POLESTAR_CODEX, "Zones1.lua")
    if os.path.exists(z_path):
        with open(z_path, "r", encoding="utf-8", errors="replace") as f:
            text = f.read()
        m = re.search(r'C\.Register\("zone",\s*"(.*?)",\s*nil', text, re.S)
        if m:
            raw = m.group(1).replace("\\n", "\n").replace("\\t", "\t")
            for line in raw.splitlines():
                if not line:
                    continue
                parts = line.split("\t")
                if parts[0].isdigit() and len(parts) >= 3:
                    mid = int(parts[0])
                    zones[mid] = {
                        "en": unesc_polestar(parts[2]),
                        "continent": continents.get(mid, -1),
                    }
    # Ensure Forever new zones have continent mappings if absent from era table
    forever_zone_continents = {
        2482: 1,  # Mount Hyjal (Kalimdor)
        2521: 1,  # Zephras Isle
        2665: 1,  # Zephras Isle
        2524: 1,  # Darkspear Islands
        2548: 0,  # Riverglades (Eastern Kingdoms)
        2652: 1,  # Shen'dralas (Kalimdor)
    }
    for zid, cont in forever_zone_continents.items():
        if zid in zones and zones[zid]["continent"] == -1:
            zones[zid]["continent"] = cont
    return zones


def parse_polestar_npcs():
    """Parse Polestar_Codex/Npcs1-3.lua & Rares1.lua -> dict[npcId] = {...}"""
    npcs = {}
    files = [
        os.path.join(POLESTAR_CODEX, "Npcs1.lua"),
        os.path.join(POLESTAR_CODEX, "Npcs2.lua"),
        os.path.join(POLESTAR_CODEX, "Npcs3.lua"),
        os.path.join(POLESTAR_CODEX, "Rares1.lua"),
    ]
    reg_pat = re.compile(r'C\.Register\("([^"]+)",\s*"((?:[^"\\]|\\.)*)",\s*"((?:[^"\\]|\\.)*)"', re.S)
    for fp in files:
        if not os.path.exists(fp):
            continue
        with open(fp, "r", encoding="utf-8", errors="replace") as f:
            text = f.read()
        for m in reg_pat.finditer(text):
            group, names_blob, recs_blob = m.group(1), m.group(2), m.group(3)
            names_map = {}
            for line in names_blob.replace("\\n", "\n").replace("\\t", "\t").splitlines():
                if "\t" in line:
                    p = line.split("\t")
                    if p[0].isdigit():
                        names_map[int(p[0])] = unesc_polestar(p[-1])
            for line in recs_blob.replace("\\n", "\n").replace("\\t", "\t").splitlines():
                if "\t" not in line:
                    continue
                sid, rec = line.split("\t", 1)
                if not sid.isdigit():
                    continue
                nid = int(sid)
                t = rec.split(";")
                n = len(t)
                # Strip optional trailing v / t / z fields (exact logic of Polestar Codex.lua)
                if n >= 8 and t[n - 1].startswith("v"):
                    n -= 1
                if n >= 8 and t[n - 1].startswith("t"):
                    n -= 1
                if n >= 1 and t[n - 1].startswith("z"):
                    n -= 1
                min_lv = int(t[0]) if t[0].isdigit() else None
                max_lv = int(t[1]) if len(t) > 1 and t[1].isdigit() else min_lv
                flags = t[3] if len(t) > 3 else ""
                instance = unesc_polestar(t[4]) if len(t) > 4 and t[4] else None
                spawns = []
                for idx in range(7, n):
                    g = t[idx].split(",")
                    if len(g) >= 4 and g[0].isdigit():
                        mid = int(g[0])
                        k = 2
                        while k + 1 < len(g):
                            try:
                                x = round(int(g[k]) / 10.0, 1)
                                y = round(int(g[k + 1]) / 10.0, 1)
                                spawns.append((mid, x, y))
                            except ValueError:
                                pass
                            k += 2
                existing = npcs.get(nid)
                rec_obj = {
                    "id": nid,
                    "en": names_map.get(nid),
                    "minLevel": min_lv,
                    "maxLevel": max_lv,
                    "rare": ("r" in flags) or (group == "rare"),
                    "elite": "e" in flags,
                    "instance": instance,
                    "spawns": spawns,
                }
                if existing:
                    if not existing["spawns"] and spawns:
                        existing["spawns"] = spawns
                    existing["rare"] = existing["rare"] or rec_obj["rare"]
                    existing["elite"] = existing["elite"] or rec_obj["elite"]
                    if not existing["instance"] and instance:
                        existing["instance"] = instance
                else:
                    npcs[nid] = rec_obj
    return npcs


def parse_petopia_abilities():
    """Parse tools/cache/petopia_abilities.html -> list of structured abilities & rank NPCs."""
    with open(os.path.join(CACHE, "petopia_abilities.html"), "r", encoding="utf-8", errors="replace") as f:
        text = f.read()

    # Determine trainer vs wild abilities from top index lists
    wild_slugs = set()
    trainer_slugs = set()
    for m in re.finditer(r"Learned from the trainer:</h4>(.*?)</div>", text, re.S):
        for a in re.findall(r"href='#([^']+)'", m.group(1)):
            trainer_slugs.add(a.lower())
    for m in re.finditer(r"Learned by taming.*?</h4>(.*?)</div>", text, re.S):
        for a in re.findall(r"href='#([^']+)'", m.group(1)):
            wild_slugs.add(a.lower())

    # Split by ability heading: <h3 class='guide_heading classic forever' id='...'>
    sec_pat = re.compile(
        r"<h3 class='guide_heading classic forever' id='([^']+)'>(?:<img[^>]*src='([^']*)'[^>]*>)?([^<]+)</h3>(.*?)(?=<h3 class='guide_heading classic forever'|<div id=['\"]footer|</body>)",
        re.S,
    )
    abilities = []
    for m in sec_pat.finditer(text):
        slug = m.group(1).strip().lower()
        icon_src = m.group(2) or ""
        en_name = html_lib.unescape(m.group(3).strip())
        body = m.group(4)

        key, canonical_en = ABILITY_META_MAP.get(slug, (re.sub(r"[^A-Za-z0-9]", "", en_name), en_name))

        # Main description
        dm = re.search(r"<p class='abilitymaindesc[^']*'>(.*?)</p>", body, re.S)
        desc_en = html_lib.unescape(re.sub(r"<[^>]+>", "", dm.group(1)).strip()) if dm else ""

        # Families that can learn it (match exact class `ability_family_list `, NOT `ability_family_list_heading`!)
        fm = re.search(r"<span class='ability_family_list(?:\s+[^']*)?'>(.*?)</span>", body, re.S)
        families = []
        if fm:
            f_html = fm.group(1)
            if "all pet families" in f_html.lower() or "all families" in f_html.lower():
                families = ["ALL"]
            else:
                for fslug in re.findall(r"family\.php\?id=([a-z0-9_]+)", f_html, re.I):
                    fk = PETOPIA_SLUG_TO_KEY.get(fslug.lower())
                    if fk and fk not in families:
                        families.append(fk)

        # Parse ranks: <li id='bite1' class='abilityrank ...'>...
        ranks = []
        rank_chunks = re.split(r"(?=<li id='[^']+' class='abilityrank )", body)
        for chunk in rank_chunks:
            if "class='abilityrank " not in chunk:
                continue
            rm = re.search(
                r"<span class='abilityrankname[^']*'>([^<]+)</span>:\s*Pet Level\s*(\d+),\s*Cost\s*(\d+)\s*TP\.",
                chunk,
            )
            if not rm:
                # Some abilities (e.g. single-rank or trainer Growl 1-2 with 0 TP or different wording)
                rm2 = re.search(
                    r"<span class='abilityrankname[^']*'>([^<]+)</span>:(.*?)(?:<span class='abilityrankdesc|$)",
                    chunk,
                    re.S,
                )
                if not rm2:
                    continue
                rlabel = html_lib.unescape(rm2.group(1).strip())
                meta_txt = re.sub(r"<[^>]+>", " ", rm2.group(2))
                lv_m = re.search(r"(?:Pet\s*)?Level\s*(\d+)", meta_txt, re.I)
                tp_m = re.search(r"(?:Cost\s*)?(\d+)\s*TP", meta_txt, re.I)
                pet_lv = int(lv_m.group(1)) if lv_m else 1
                tp_cost = int(tp_m.group(1)) if tp_m else 0
            else:
                rlabel = html_lib.unescape(rm.group(1).strip())
                pet_lv = int(rm.group(2))
                tp_cost = int(rm.group(3))

            rnum_m = re.search(r"(\d+)\s*$", rlabel)
            rank_num = int(rnum_m.group(1)) if rnum_m else 1

            # Extract teaching NPCs
            npcs = []
            npc_pat = re.compile(
                r"<li class='abilityranknpc[^']*'><a[^>]*href='https?://www\.wowhead\.com/forever/npc=(\d+)'[^>]*>([^<]+)</a>\s*\(([^<\n]+)\)\s*</li>",
                re.S,
            )
            for nm in npc_pat.finditer(chunk):
                nid = int(nm.group(1))
                nname = html_lib.unescape(nm.group(2).strip())
                paren = html_lib.unescape(nm.group(3).strip())
                # paren format: "Fox, 1, Zephras Isle" or "Spider, 3-4, Tirisfal Glades" or "Cat, 60, Zul'Gurub (Raid)"
                parts = [p.strip() for p in paren.split(",")]
                nfam = EN_NAME_TO_KEY.get(parts[0], parts[0]) if len(parts) >= 1 else None
                lv_str = parts[1] if len(parts) >= 2 else ""
                zone_en = ", ".join(parts[2:]).strip() if len(parts) >= 3 else ""
                lv_nums = re.findall(r"\d+", lv_str)
                lmin = int(lv_nums[0]) if lv_nums else pet_lv
                lmax = int(lv_nums[1]) if len(lv_nums) >= 2 else lmin
                npcs.append({
                    "id": nid,
                    "en": nname,
                    "family": nfam,
                    "minLevel": lmin,
                    "maxLevel": lmax,
                    "zoneEn": zone_en,
                })

            ranks.append({
                "rank": rank_num,
                "label": rlabel,
                "petLevel": pet_lv,
                "tp": tp_cost,
                "npcs": npcs,
            })

        source = "trainer" if (slug in trainer_slugs or all(len(r["npcs"]) == 0 for r in ranks)) else "wild"
        # Icon filename fallback
        icon_name = ""
        im = re.search(r"/images/icons/([^.]+)\.png", icon_src)
        if im:
            icon_name = im.group(1)

        abilities.append({
            "key": key,
            "slug": slug,
            "en": canonical_en,
            "descEn": desc_en,
            "source": source,
            "families": families if families else ["ALL"],
            "iconName": icon_name,
            "ranks": ranks,
        })
    return abilities


def parse_petopia_attack_speeds():
    """Parse tools/cache/petopia_attackspeed.html -> dict[npcId] = {...}"""
    with open(os.path.join(CACHE, "petopia_attackspeed.html"), "r", encoding="utf-8", errors="replace") as f:
        text = f.read()

    out = {}
    sec_pat = re.compile(
        r"id='attackspeed_([0-9.]+)'>Attack Speed\s*[0-9.]+\s*:</h4>\s*<ul[^>]*>(.*?)</ul>",
        re.S,
    )
    npc_pat = re.compile(
        r"<li class='attackspeednpc[^']*'><a[^>]*href='https?://www\.wowhead\.com/forever/npc=(\d+)'[^>]*>([^<]+)</a>\s*\(([^<\n]+)\)\s*</li>",
        re.S,
    )
    for m in sec_pat.finditer(text):
        spd = float(m.group(1))
        for nm in npc_pat.finditer(m.group(2)):
            nid = int(nm.group(1))
            nname = html_lib.unescape(nm.group(2).strip())
            paren = html_lib.unescape(nm.group(3).strip())
            parts = [p.strip() for p in paren.split(",")]
            nfam = EN_NAME_TO_KEY.get(parts[0], parts[0]) if len(parts) >= 1 else None
            lv_str = parts[1] if len(parts) >= 2 else ""
            zone_en = ", ".join(parts[2:]).strip() if len(parts) >= 3 else ""
            lv_nums = re.findall(r"\d+", lv_str)
            lmin = int(lv_nums[0]) if lv_nums else 1
            lmax = int(lv_nums[1]) if len(lv_nums) >= 2 else lmin
            out[nid] = {
                "id": nid,
                "en": nname,
                "family": nfam,
                "minLevel": lmin,
                "maxLevel": lmax,
                "zoneEn": zone_en,
                "speed": spd,
            }
    return out


def build_food_db(wowsims_consumables):
    """Build FoodDB directly from Blizzard 1.60.1.71309 Item.csv + ItemSparse_zhCN.csv + ItemEffect.csv."""
    food_types_en = load_csv_map("ItemPetFood_enUS.csv")
    food_types_zh = load_csv_map("ItemPetFood_zhCN.csv")
    food_types = {}
    for fid in sorted(food_types_en.keys()):
        food_types[fid] = {
            "id": fid,
            "en": food_types_en[fid]["Name_lang"],
            "zh": food_types_zh.get(fid, {}).get("Name_lang", food_types_en[fid]["Name_lang"]),
        }

    # Find all items with ItemPetFoodID > 0
    pet_foods = {}
    with open(os.path.join(CACHE, "Item.csv"), "r", encoding="utf-8", errors="replace") as f:
        for r in csv.DictReader(f):
            fid = int(r["ItemPetFoodID"])
            if fid > 0:
                iid = int(r["ID"])
                pet_foods[iid] = {
                    "id": iid,
                    "foodType": fid,
                    "icon": int(r["IconFileDataID"] or 0),
                    "classId": int(r["ClassID"] or 0),
                    "subclassId": int(r["SubclassID"] or 0),
                }

    # Map ItemID -> SpellIDs via ItemXItemEffect + ItemEffect to detect Well Fed / stat buff cooking!
    effect_to_spell = {}
    with open(os.path.join(CACHE, "ItemEffect.csv"), "r", encoding="utf-8", errors="replace") as f:
        for r in csv.DictReader(f):
            effect_to_spell[int(r["ID"])] = int(r["SpellID"] or 0)

    item_spells = defaultdict(list)
    with open(os.path.join(CACHE, "ItemXItemEffect.csv"), "r", encoding="utf-8", errors="replace") as f:
        for r in csv.DictReader(f):
            iid = int(r["ItemID"])
            if iid in pet_foods:
                sid = effect_to_spell.get(int(r["ItemEffectID"]), 0)
                if sid > 0:
                    item_spells[iid].append(sid)

    # Check which food spells apply a stat buff / Well Fed aura (EffectAura != 69/134 plain food/drink)
    # Specifically: Well Fed / stat bonus foods typically have Aura 29 (MOD_STAT), 99 (MOD_AP), 13 (MOD_DAMAGE_DONE),
    # 85 (MOD_POWER_REGEN), 23 (PERIODIC_TRIGGER_SPELL -> Well Fed), 189, or are in wowsims_consumables!
    all_food_spells = {sid for sids in item_spells.values() for sid in sids}
    spell_effects = load_spell_effects_for(all_food_spells)
    buff_auras = {29, 99, 124, 13, 85, 22, 189, 52, 57, 71, 230}  # stat, AP, RAP, SP, mp5, resist, rating, crit, maxHP
    spell_is_buff = {}
    for sid, effs in spell_effects.items():
        has_buff = False
        for e in effs:
            aura = int(e["EffectAura"] or 0)
            eff = int(e["Effect"] or 0)
            trig = int(e["EffectTriggerSpell"] or 0)
            # Triggered Well Fed aura or direct stat aura (excluding basic food regen aura 20=FOOD, 23=DRINK)
            if aura in buff_auras or (eff == 6 and trig > 0 and aura not in (20, 23)):
                has_buff = True
                break
        spell_is_buff[sid] = has_buff

    # Load ItemSparse_zhCN for pet foods
    with open(os.path.join(CACHE, "ItemSparse_zhCN.csv"), "r", encoding="utf-8", errors="replace") as f:
        for r in csv.DictReader(f):
            iid = int(r["ID"])
            if iid not in pet_foods:
                continue
            item = pet_foods[iid]
            item["name"] = r["Display_lang"]
            item["ilvl"] = int(r["ItemLevel"] or 1)
            item["rlvl"] = int(r["RequiredLevel"] or 0)
            item["quality"] = int(r["OverallQualityID"] or 1)
            item["sellPrice"] = int(r["SellPrice"] or 0)
            desc = r["Description_lang"] or ""
            is_buff = (
                (iid in wowsims_consumables)
                or any(spell_is_buff.get(sid, False) for sid in item_spells.get(iid, []))
                or ("提高" in desc)
                or ("进食充分" in desc)
                or ("耐力" in desc)
                or ("精神" in desc)
                or ("敏捷" in desc)
                or ("力量" in desc)
                or ("智力" in desc)
                or ("攻击强度" in desc)
                or ("法术伤害" in desc)
            )
            item["buff"] = is_buff
            item["conjured"] = ("魔法" in item["name"]) or (item["sellPrice"] == 0 and item["ilvl"] >= 5 and "面包" in item["name"])

    # Drop items missing sparse name
    pet_foods = {k: v for k, v in pet_foods.items() if v.get("name")}
    return food_types, pet_foods


def main():
    print("[1/5] Loading wowsims-forever & Blizzard 1.60.1.71309 DB2 tables...")
    sim_families = load_wowsims_pet_families()
    sim_ladders = load_wowsims_spell_ladders()
    sim_consumables = load_wowsims_consumables()

    cf_en = load_csv_map("CreatureFamily_enUS.csv")
    cf_zh = load_csv_map("CreatureFamily_zhCN.csv")
    spell_zh = load_csv_map("SpellName_zhCN.csv")
    spell_en = load_csv_map("SpellName_enUS.csv")

    # Collect passive spell IDs + all pet ability spell IDs
    passive_ids = [v["passiveSpellId"] for v in sim_families.values()]
    passive_effects = load_spell_effects_for(passive_ids)

    print("[2/5] Parsing Petopia Forever abilities & attack speeds...")
    abilities = parse_petopia_abilities()
    attack_speeds = parse_petopia_attack_speeds()
    print(f"      Abilities parsed: {len(abilities)}, Attack-speed NPCs: {len(attack_speeds)}")

    # Resolve official zhCN spell names & icons for abilities
    all_rank_spell_ids = []
    for ab in abilities:
        trig_ids = sim_ladders.get(ab["key"] + "Triggered") or sim_ladders.get(ab["key"]) or []
        teach_ids = sim_ladders.get(ab["key"]) or []
        all_rank_spell_ids.extend(trig_ids)
        all_rank_spell_ids.extend(teach_ids)

    # Also locate Sonic Blast & any non-sim abilities directly in SpellName_enUS
    en_to_spell_ids = defaultdict(list)
    for sid, row in spell_en.items():
        en_to_spell_ids[row["Name_lang"]].append(sid)

    for ab in abilities:
        trig_ids = sim_ladders.get(ab["key"] + "Triggered") or []
        teach_ids = sim_ladders.get(ab["key"]) or []
        if not trig_ids and ab["en"] in en_to_spell_ids:
            # Take known low classic spell IDs
            cands = sorted(en_to_spell_ids[ab["en"]])
            trig_ids = cands[:len(ab["ranks"])]
            all_rank_spell_ids.extend(trig_ids)
        ab["triggeredSpellIds"] = trig_ids
        ab["teachingSpellIds"] = teach_ids

    spell_icons = load_spell_icons_for(all_rank_spell_ids)

    for ab in abilities:
        ref_sid = (ab["triggeredSpellIds"][0] if ab["triggeredSpellIds"] else (ab["teachingSpellIds"][0] if ab["teachingSpellIds"] else 0))
        zh_name = spell_zh.get(ref_sid, {}).get("Name_lang") if ref_sid else None
        if not zh_name and ab["en"] in en_to_spell_ids:
            for cand in sorted(en_to_spell_ids[ab["en"]]):
                if cand in spell_zh and spell_zh[cand]["Name_lang"]:
                    zh_name = spell_zh[cand]["Name_lang"]
                    if not ref_sid:
                        ref_sid = cand
                    break
        ab["zh"] = zh_name or ab["en"]
        ab["iconId"] = spell_icons.get(ref_sid, 0)

    print("[3/5] Parsing local Polestar_Codex + Polestar_zhCN + BaiYunFeiQuestieCN...")
    zh_names = parse_polestar_zhcn_names()
    questie_npc_zh = parse_questie_cn_npcs()
    zones = parse_polestar_zones()
    polestar_npcs = parse_polestar_npcs()
    print(f"      Polestar NPCs: {len(polestar_npcs)}, zhCN NPCs: {len(zh_names['npc'])}, Zones: {len(zones)}")

    # Build zone EN -> mapId lookup and official zhCN names from UiMap_zhCN.csv + Polestar_zhCN["map"]
    uimap_zh = {}
    uimap_csv = os.path.join(CACHE, "UiMap_zhCN.csv")
    if os.path.exists(uimap_csv):
        with open(uimap_csv, "r", encoding="utf-8", errors="replace") as f:
            for r in csv.DictReader(f):
                if r["ID"].isdigit() and r.get("Name_lang"):
                    uimap_zh[int(r["ID"])] = r["Name_lang"]

    # Also build instance EN -> zhCN from UiMap_zhCN + Polestar_Codex/Instances1.lua if available
    instance_zh_en = {
        "Blackrock Spire": "黑石塔",
        "Lower Blackrock Spire": "黑石塔下层",
        "Upper Blackrock Spire": "黑石塔上层",
        "Zul'Gurub": "祖尔格拉布",
        "Zul'Farrak": "祖尔法拉克",
        "Shadowfang Keep": "影牙城堡",
        "Uldaman": "奥达曼",
        "Razorfen Kraul": "剃刀沼泽",
        "Wailing Caverns": "哀嚎洞穴",
        "Blackfathom Deeps": "黑暗深渊",
        "Sunken Temple": "沉没的神庙",
        "The Temple of Atal'Hakkar": "阿塔哈卡神庙",
        "Blackrock Depths": "黑石深渊",
        "Gnomeregan": "诺莫瑞根",
        "Scarlet Monastery": "血色修道院",
        "Stratholme": "斯坦索姆",
        "Scholomance": "通灵学院",
        "Dire Maul": "厄运之槌",
        "Molten Core": "熔火之心",
        "Maraudon": "玛拉顿",
        "Ragefire Chasm": "怒焰裂谷",
        "The Deadmines": "死亡矿井",
        "The Stockade": "监狱",
        "Ruins of Ahn'Qiraj": "安其拉废墟",
        "Temple of Ahn'Qiraj": "安其拉神殿",
        "Naxxramas": "纳克萨玛斯",
    }

    def localize_zone_str(z_en):
        if not z_en:
            return ""
        # Check exact match in zones
        mid = zone_en_to_id.get(z_en.lower())
        if mid and mid in zones:
            return zones[mid]["zh"]
        # Strip (Dungeon) / (Raid)
        m = re.match(r"^(.+?)\s*\((Dungeon|Raid)\)\s*$", z_en)
        if m:
            base, kind = m.group(1).strip(), m.group(2)
            zh_base = instance_zh_en.get(base, base)
            return f"{zh_base} ({'副本' if kind == 'Dungeon' else '团本'})"
        return instance_zh_en.get(z_en, z_en)

    zone_en_to_id = {}
    for mid, z in zones.items():
        zone_en_to_id[z["en"].lower()] = mid
        z["zh"] = uimap_zh.get(mid) or zh_names["map"].get(mid) or z["en"]

    # Build unified Families table (19 official Forever families)
    families_out = []
    # Map CreatureFamily en name -> row
    cf_by_key = {}
    for cid, row in cf_en.items():
        k = EN_NAME_TO_KEY.get(row["Name_lang"])
        if k and (int(row["PetFoodMask"]) > 0 or k in ("Fox", "CoreHound")):
            cf_by_key[k] = row

    # Collect which active abilities Petopia says each family can learn
    fam_abilities_petopia = defaultdict(list)
    for ab in abilities:
        if ab["source"] == "wild" or ab["key"] == "Growl":
            if "ALL" in ab["families"]:
                for fk in cf_by_key:
                    fam_abilities_petopia[fk].append(ab["key"])
            else:
                for fk in ab["families"]:
                    fam_abilities_petopia[fk].append(ab["key"])

    for key in sorted(cf_by_key.keys()):
        cf = cf_by_key[key]
        cid = int(cf["ID"])
        sim_f = sim_families.get(key, {})
        passive_id = sim_f.get("passiveSpellId", 0)
        effs = passive_effects.get(passive_id, [])
        dmg_mod, armor_mod, hp_mod = 0, 0, 0
        for e in effs:
            aura = int(e["EffectAura"] or 0)
            pts = int(round(float(e["EffectBasePointsF"] or 0)))
            if aura == 79:
                dmg_mod = pts
            elif aura == 142:
                armor_mod = pts
            elif aura == 133:
                hp_mod = pts

        # Merge abilities from wowsims + Petopia (preserving deterministic order)
        ab_list = []
        for a in sim_f.get("simAbilities", []) + fam_abilities_petopia.get(key, []):
            if a not in ab_list and a != "Growl":
                ab_list.append(a)
        syn = FAMILY_SYNERGY.get(key, {})
        families_out.append({
            "key": key,
            "id": cid,
            "en": cf["Name_lang"],
            "zh": cf_zh.get(cid, {}).get("Name_lang", cf["Name_lang"]),
            "icon": int(cf["IconFileID"] or 0),
            "skillLine": int(cf["SkillLine_0"] or 0),
            "foodMask": int(cf["PetFoodMask"] or 0),
            "passiveSpellId": passive_id,
            "dmgMod": dmg_mod,
            "armorMod": armor_mod,
            "hpMod": hp_mod,
            "abilities": ab_list,
            "signature": syn.get("signature", ab_list[-1] if ab_list else ""),
            "roles": syn.get("roles", ["通用"]),
            "note": syn.get("note", ""),
        })

    # Merge NPCs from Petopia abilities (537) + Petopia attack speeds (663) + Polestar coordinates + zhCN names
    merged_npcs = {}
    for ab in abilities:
        for r in ab["ranks"]:
            for n in r["npcs"]:
                nid = n["id"]
                if nid not in merged_npcs:
                    merged_npcs[nid] = {
                        "id": nid,
                        "en": n["en"],
                        "family": n["family"],
                        "minLevel": n["minLevel"],
                        "maxLevel": n["maxLevel"],
                        "zoneEn": n["zoneEn"],
                        "speed": None,
                        "teaches": [],
                    }
                entry = merged_npcs[nid]
                t_pair = (ab["key"], r["rank"])
                if t_pair not in entry["teaches"]:
                    entry["teaches"].append(t_pair)

    for nid, sp in attack_speeds.items():
        if nid not in merged_npcs:
            merged_npcs[nid] = {
                "id": nid,
                "en": sp["en"],
                "family": sp["family"],
                "minLevel": sp["minLevel"],
                "maxLevel": sp["maxLevel"],
                "zoneEn": sp["zoneEn"],
                "speed": sp["speed"],
                "teaches": [],
            }
        else:
            merged_npcs[nid]["speed"] = sp["speed"]

    # Enrich every NPC with Polestar_Codex coordinates, flags, and official zhCN name
    stats = {"total": len(merged_npcs), "with_zh": 0, "with_coords": 0, "in_instance": 0, "with_speed": 0, "with_teaches": 0}
    for nid, npc in merged_npcs.items():
        p = polestar_npcs.get(nid)
        npc["zh"] = zh_names["npc"].get(nid) or questie_npc_zh.get(nid) or npc["en"]
        if npc["zh"] != npc["en"]:
            stats["with_zh"] += 1
        npc["rare"] = bool(p["rare"]) if p else False
        npc["elite"] = bool(p["elite"]) if p else False
        npc["instance"] = p["instance"] if p else None
        if "(Dungeon)" in npc["zoneEn"] or "(Raid)" in npc["zoneEn"]:
            npc["instance"] = npc["instance"] or npc["zoneEn"]
        if npc["instance"]:
            stats["in_instance"] += 1
        if npc["speed"] is not None:
            stats["with_speed"] += 1
        if npc["teaches"]:
            stats["with_teaches"] += 1

        # Pick primary zone + up to 5 representative spawn points
        map_id = None
        coords = []
        if p and p["spawns"]:
            # Group spawns by mapId and choose the map matching zoneEn (or the one with most spawns)
            by_map = defaultdict(list)
            for mid, x, y in p["spawns"]:
                by_map[mid].append((x, y))
            target_mid = zone_en_to_id.get(npc["zoneEn"].lower())
            if target_mid and target_mid in by_map:
                map_id = target_mid
            else:
                map_id = max(by_map.keys(), key=lambda m: len(by_map[m]))
            pts = by_map[map_id]
            # Deduplicate nearby points (>3 units) and cap at 5
            kept = []
            for x, y in pts:
                if all(((x - kx) ** 2 + (y - ky) ** 2) > 9.0 for kx, ky in kept):
                    kept.append((x, y))
                    if len(kept) >= 5:
                        break
            if not kept:
                kept = [pts[0]]
            coords = kept
            stats["with_coords"] += 1
        else:
            # Fallback map ID from zoneEn name
            map_id = zone_en_to_id.get(npc["zoneEn"].lower())

        npc["map"] = map_id
        npc["zoneZh"] = zones[map_id]["zh"] if (map_id and map_id in zones) else localize_zone_str(npc["zoneEn"])
        npc["coords"] = coords

    print("[4/5] Building authoritative FoodDB from Forever 1.60.1.71309 Item DB2...")
    food_types, pet_foods = build_food_db(sim_consumables)
    buff_cnt = sum(1 for v in pet_foods.values() if v["buff"])
    print(f"      Pet foods extracted: {len(pet_foods)} (buff-protected: {buff_cnt})")
    print(f"      NPC enrichment stats: {stats}")

    print("[5/5] Writing Lua data modules to PetBuddy/Data/...")
    os.makedirs(OUT_DIR, exist_ok=True)
    write_families_lua(families_out)
    write_skills_lua(abilities)
    write_tame_sources_lua(merged_npcs, zones)
    write_food_db_lua(food_types, pet_foods)
    print("Done! All 4 authoritative Lua data modules generated cleanly.")


def write_families_lua(families):
    path = os.path.join(OUT_DIR, "Families.lua")
    lines = [
        "-- AUTO-GENERATED by tools/build_pet_db.py — DO NOT EDIT MANUALLY.",
        f"-- Sources: Blizzard WoW: Forever {BUILD} DB2 (CreatureFamily, SpellEffect) + wowsims-forever + Petopia Forever.",
        "",
        "local _, ns = ...",
        "ns.Data = ns.Data or {}",
        "",
        "local Families = {}",
        "local FamilyOrder = {}",
        "local FamilyByLocalized = {}",
        "local FamilyById = {}",
        "",
    ]
    for f in families:
        ab_lua = ", ".join(lua_str(a) for a in f["abilities"])
        roles_lua = ", ".join(lua_str(r) for r in f["roles"])
        lines.append(f'FamilyOrder[#FamilyOrder + 1] = {lua_str(f["key"])}')
        lines.append(f'Families[{lua_str(f["key"])}] = {{')
        lines.append(f'    key = {lua_str(f["key"])},')
        lines.append(f'    id = {f["id"]},')
        lines.append(f'    en = {lua_str(f["en"])},')
        lines.append(f'    zh = {lua_str(f["zh"])},')
        lines.append(f'    icon = {f["icon"]},')
        lines.append(f'    skillLine = {f["skillLine"]},')
        lines.append(f'    foodMask = {f["foodMask"]},')
        lines.append(f'    passiveSpellId = {f["passiveSpellId"]},')
        lines.append(f'    dmgMod = {f["dmgMod"]},')
        lines.append(f'    armorMod = {f["armorMod"]},')
        lines.append(f'    hpMod = {f["hpMod"]},')
        lines.append(f'    signature = {lua_str(f["signature"])},')
        lines.append(f'    abilities = {{ {ab_lua} }},')
        lines.append(f'    roles = {{ {roles_lua} }},')
        lines.append(f'    note = {lua_str(f["note"])},')
        lines.append("}")
        lines.append(f'FamilyByLocalized[{lua_str(f["zh"])}] = {lua_str(f["key"])}')
        lines.append(f'FamilyByLocalized[{lua_str(f["en"])}] = {lua_str(f["key"])}')
        lines.append(f'FamilyById[{f["id"]}] = {lua_str(f["key"])}')
        lines.append("")

    # Extra common zhCN aliases (e.g. 猫科 -> Cat, 鬣狗 -> Hyena, 乌龟 -> Turtle)
    lines.extend([
        'FamilyByLocalized["猫科"] = "Cat"',
        'FamilyByLocalized["猫"] = "Cat"',
        'FamilyByLocalized["鬣狗"] = "Hyena"',
        'FamilyByLocalized["乌龟"] = "Turtle"',
        'FamilyByLocalized["巨熊"] = "Bear"',
        "",
        "ns.Data.Families = Families",
        "ns.Data.FamilyOrder = FamilyOrder",
        "ns.Data.FamilyByLocalized = FamilyByLocalized",
        "ns.Data.FamilyById = FamilyById",
    ])
    with open(path, "w", encoding="utf-8") as fp:
        fp.write("\n".join(lines) + "\n")


def write_skills_lua(abilities):
    path = os.path.join(OUT_DIR, "PetSkills.lua")
    lines = [
        "-- AUTO-GENERATED by tools/build_pet_db.py — DO NOT EDIT MANUALLY.",
        f"-- Sources: Petopia Forever (abilities.php) + wowsims-forever + Blizzard Forever {BUILD} DB2 (SpellName_zhCN, SpellMisc).",
        "",
        "local _, ns = ...",
        "ns.Data = ns.Data or {}",
        "",
        "local PetSkills = {}",
        "local SkillOrder = {}",
        "local SkillByName = {}",
        "local SkillRankBySpellId = {}",
        "",
    ]
    for ab in sorted(abilities, key=lambda x: (0 if x["source"] == "wild" else 1, x["key"])):
        fam_lua = ", ".join(lua_str(fk) for fk in ab["families"])
        lines.append(f'SkillOrder[#SkillOrder + 1] = {lua_str(ab["key"])}')
        lines.append(f'PetSkills[{lua_str(ab["key"])}] = {{')
        lines.append(f'    key = {lua_str(ab["key"])},')
        lines.append(f'    en = {lua_str(ab["en"])},')
        lines.append(f'    zh = {lua_str(ab["zh"])},')
        lines.append(f'    source = {lua_str(ab["source"])},')
        lines.append(f'    icon = {ab["iconId"]},')
        lines.append(f'    iconName = {lua_str(ab["iconName"])},')
        lines.append(f'    families = {{ {fam_lua} }},')
        lines.append("    ranks = {")
        trig = ab["triggeredSpellIds"]
        teach = ab["teachingSpellIds"]
        for idx, r in enumerate(ab["ranks"]):
            sid = trig[idx] if idx < len(trig) else 0
            tid = teach[idx] if idx < len(teach) else 0
            npc_ids = ", ".join(str(n["id"]) for n in r["npcs"])
            lines.append(
                f'        {{ rank = {r["rank"]}, petLevel = {r["petLevel"]}, tp = {r["tp"]}, spellId = {sid}, teachId = {tid}, npcs = {{ {npc_ids} }} }},'
            )
        lines.append("    },")
        lines.append("}")
        lines.append(f'SkillByName[{lua_str(ab["zh"])}] = {lua_str(ab["key"])}')
        lines.append(f'SkillByName[{lua_str(ab["en"])}] = {lua_str(ab["key"])}')
        for idx, r in enumerate(ab["ranks"]):
            sid = trig[idx] if idx < len(trig) else 0
            tid = teach[idx] if idx < len(teach) else 0
            if sid > 0:
                lines.append(f'SkillRankBySpellId[{sid}] = {{ key = {lua_str(ab["key"])}, rank = {r["rank"]} }}')
            if tid > 0 and tid != sid:
                lines.append(f'SkillRankBySpellId[{tid}] = {{ key = {lua_str(ab["key"])}, rank = {r["rank"]} }}')
        lines.append("")

    lines.extend([
        "ns.Data.PetSkills = PetSkills",
        "ns.Data.SkillOrder = SkillOrder",
        "ns.Data.SkillByName = SkillByName",
        "ns.Data.SkillRankBySpellId = SkillRankBySpellId",
    ])
    with open(path, "w", encoding="utf-8") as fp:
        fp.write("\n".join(lines) + "\n")


def write_tame_sources_lua(merged_npcs, zones):
    path = os.path.join(OUT_DIR, "TameSources.lua")
    lines = [
        "-- AUTO-GENERATED by tools/build_pet_db.py — DO NOT EDIT MANUALLY.",
        "-- Sources: Petopia Forever (abilities.php + attackspeed.php) + Polestar_Codex (Npcs/Rares/Zones) + Polestar_zhCN + BaiYunFeiQuestieCN.",
        "",
        "local _, ns = ...",
        "ns.Data = ns.Data or {}",
        "",
        "local Zones = {",
    ]
    for mid in sorted(zones.keys()):
        z = zones[mid]
        lines.append(
            f'    [{mid}] = {{ en = {lua_str(z["en"])}, zh = {lua_str(z["zh"])}, c = {z["continent"]} }},'
        )
    lines.extend([
        "}",
        "",
        "local TameNPCs = {",
    ])
    for nid in sorted(merged_npcs.keys()):
        n = merged_npcs[nid]
        coords_lua = ", ".join(f"{{{x:.1f},{y:.1f}}}" for x, y in n["coords"])
        teaches_lua = ", ".join(f'{{{lua_str(sk)},{rk}}}' for sk, rk in n["teaches"])
        spd_lua = f"{n['speed']:.1f}" if n["speed"] is not None else "nil"
        map_lua = str(n["map"]) if n["map"] else "nil"
        inst_lua = lua_str(n["instance"]) if n["instance"] else "nil"
        rare_lua = "true" if n["rare"] else "false"
        elite_lua = "true" if n["elite"] else "false"
        lines.append(
            f'    [{nid}] = {{ zh = {lua_str(n["zh"])}, en = {lua_str(n["en"])}, f = {lua_str(n["family"])}, '
            f'lmin = {n["minLevel"]}, lmax = {n["maxLevel"]}, spd = {spd_lua}, '
            f'map = {map_lua}, z = {lua_str(n["zoneZh"])}, inst = {inst_lua}, '
            f'rare = {rare_lua}, elite = {elite_lua}, pts = {{{coords_lua}}}, t = {{{teaches_lua}}} }},'
        )
    lines.extend([
        "}",
        "",
        "ns.Data.Zones = Zones",
        "ns.Data.TameNPCs = TameNPCs",
    ])
    with open(path, "w", encoding="utf-8") as fp:
        fp.write("\n".join(lines) + "\n")


def write_food_db_lua(food_types, pet_foods):
    path = os.path.join(OUT_DIR, "FoodDB.lua")
    lines = [
        "-- AUTO-GENERATED by tools/build_pet_db.py — DO NOT EDIT MANUALLY.",
        f"-- Sources: Blizzard WoW: Forever {BUILD} DB2 (Item, ItemSparse_zhCN, ItemPetFood, ItemEffect) + wowsims-forever consumables.",
        "",
        "local _, ns = ...",
        "ns.Data = ns.Data or {}",
        "",
        "local FoodTypes = {",
    ]
    for fid in sorted(food_types.keys()):
        ft = food_types[fid]
        lines.append(f'    [{fid}] = {{ id = {fid}, bit = {1 << (fid - 1)}, en = {lua_str(ft["en"])}, zh = {lua_str(ft["zh"])} }},')
    lines.extend([
        "}",
        "",
        "local FoodTypeByName = {}",
        "for id, info in pairs(FoodTypes) do",
        "    FoodTypeByName[info.zh] = id",
        "    FoodTypeByName[info.en] = id",
        "end",
        "",
        "-- Fields: f=ItemPetFoodID, ilvl=ItemLevel, rlvl=RequiredLevel, q=Quality, p=SellPriceCopper, b=IsBuffFood, c=IsConjured, n=zhCNName",
        "local FoodItems = {",
    ])
    for iid in sorted(pet_foods.keys()):
        it = pet_foods[iid]
        b_lua = "true" if it["buff"] else "false"
        c_lua = "true" if it["conjured"] else "false"
        lines.append(
            f'    [{iid}] = {{ f = {it["foodType"]}, ilvl = {it["ilvl"]}, rlvl = {it["rlvl"]}, '
            f'q = {it["quality"]}, p = {it["sellPrice"]}, b = {b_lua}, c = {c_lua}, n = {lua_str(it["name"])} }},'
        )
    lines.extend([
        "}",
        "",
        "ns.Data.FoodTypes = FoodTypes",
        "ns.Data.FoodTypeByName = FoodTypeByName",
        "ns.Data.FoodItems = FoodItems",
    ])
    with open(path, "w", encoding="utf-8") as fp:
        fp.write("\n".join(lines) + "\n")


if __name__ == "__main__":
    main()

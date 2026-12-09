-- PetBuddy Systems/MacroPresets.lua
-- Curated WoW: Forever Hunter Pet macros (100% compliant, localized via live SpellID lookup).

local _, ns = ...
local Safe = ns.Safe
local Compat = ns.Compat

local MacroPresets = {}
ns.MacroPresets = MacroPresets

local format = string.format

local function sp(id, fallback)
    return Compat.GetSpellName(id) or fallback
end

function MacroPresets:GetPresets()
    local mark = sp(1130, "猎人印记")
    local feign = sp(5384, "假死")
    local callPet = sp(883, "召唤宠物")
    local revivePet = sp(982, "复活宠物")
    local mendPet = sp(136, "治疗宠物")
    local dismissPet = sp(2641, "解散野兽")
    local beastLore = sp(1462, "野兽知识")
    local freezeTrap = sp(1499, "冰冻陷阱")
    local tameBeast = sp(1515, "驯服野兽")
    local intimidation = sp(19577, "胁迫")
    local dash = sp(23099, "突进")

    return {
        {
            id = "PB_Pull",
            name = "PB_印记开怪",
            icon = 132212,
            title = "一键印记 + 宠物冲锋开怪",
            desc = "给目标上猎人印记并立刻派出宠物攻击，Alt 按住仅召回跟随。",
            body = format("#showtooltip %s\n/petfollow [mod:alt]\n/stopmacro [mod:alt]\n/cast %s\n/petattack", mark, mark),
        },
        {
            id = "PB_Feign",
            name = "PB_假死收宠",
            icon = 132293,
            title = "脱战假死 + 收宠防拉怪",
            desc = "立即停止自动射击、让宠物被动跟随并施放假死，避免宠物继续打怪导致假死失败。",
            body = format("#showtooltip %s\n/stopcasting\n/stopattack\n/petpassive\n/petfollow\n/cast %s", feign, feign),
        },
        {
            id = "PB_Care",
            name = "PB_宠三合一",
            icon = 132179,
            title = "召唤 / 复活 / 治疗三合一",
            desc = "无宠时召唤，宠物阵亡或按住 Shift 时复活，存活时施放治疗宠物。",
            body = format("#showtooltip\n/cast [nopet] %s; [@pet,dead][mod:shift] %s; %s", callPet, revivePet, mendPet),
        },
        {
            id = "PB_Dismiss",
            name = "PB_解散切换",
            icon = 136095,
            title = "跳台解散 / 召唤切换",
            desc = "有宠时快速解散野兽（副本跳台防引怪），无宠时一键召唤。",
            body = format("#showtooltip\n/cast [pet] %s; %s", dismissPet, callPet),
        },
        {
            id = "PB_ToggleAtk",
            name = "PB_攻防切换",
            icon = 132152,
            title = "宠物攻击 / 召回智能切换",
            desc = "有敌对目标时派宠攻击并切防御，按住 Alt 或无目标时立刻召回被动跟随。",
            body = "/petpassive [mod:alt][noexists][help]\n/petfollow [mod:alt][noexists][help]\n/petdefensive [harm,nomod:alt]\n/petattack [harm,nomod:alt]",
        },
        {
            id = "PB_BeastLore",
            name = "PB_野兽侦查",
            icon = 132270,
            title = "鼠标指向【野兽知识】侦查",
            desc = "无需切目标，悬停野兽直接施放野兽知识并触发 PetBuddy 自动采集坐标与技能。",
            body = format("#showtooltip %s\n/cast [@mouseover,exists,nodead][] %s", beastLore, beastLore),
        },
        {
            id = "PB_Tame",
            name = "PB_冰冻抓宠",
            icon = 132164,
            title = "无伤抓宠（冰冻陷阱 + 驯服）",
            desc = "普通点击放冰冻陷阱，按住 Shift 引导驯服野兽（抓稀有或精英教学怪必备）。",
            body = format("#showtooltip\n/cast [mod:shift] %s; %s", tameBeast, freezeTrap),
        },
        {
            id = "PB_Control",
            name = "PB_突进胁迫",
            icon = 132111,
            title = "宠物突进 + 胁迫打断",
            desc = "让宠物对当前目标或鼠标指向目标开突进并释放胁迫打断/眩晕。",
            body = format("#showtooltip %s\n/petattack [@mouseover,harm,nodead][]\n/cast %s\n/cast %s", intimidation, dash, intimidation),
        },
    }
end

function MacroPresets:InstallMacro(preset)
    if not preset then
        return false, "无效宏模板"
    end
    if Safe.InCombat() then
        return false, "战斗中无法创建或修改宏，请脱战后再点击。"
    end
    if type(_G.GetMacroIndexByName) ~= "function" or type(_G.CreateMacro) ~= "function" then
        return false, "当前环境不支持宏写入 API。"
    end

    local idx = Safe.Int(Safe.Call(_G.GetMacroIndexByName, preset.name), 0) or 0
    if idx > 0 and type(_G.EditMacro) == "function" then
        local ok = pcall(_G.EditMacro, idx, preset.name, preset.icon or "INV_MISC_QUESTIONMARK", preset.body)
        if ok then
            Safe.Print(format("已更新角色宏：%s", preset.name))
            return true, "updated"
        end
        return false, "更新宏失败"
    end

    -- Check per-character macro cap (usually 18)
    if type(_G.GetNumMacros) == "function" then
        local ok, _, numChar = pcall(_G.GetNumMacros)
        numChar = ok and Safe.Int(numChar, 0) or 0
        local maxChar = Safe.Int(_G.MAX_CHARACTER_MACROS, 18) or 18
        if numChar >= maxChar then
            return false, format("角色专用宏已满（%d/%d），请先清理一个宏位。", numChar, maxChar)
        end
    end

    local ok, newIdx = pcall(_G.CreateMacro, preset.name, preset.icon or "INV_MISC_QUESTIONMARK", preset.body, true)
    if ok and newIdx then
        Safe.Print(format("已创建角色宏：%s（可打开 /m 拖入动作条）", preset.name))
        return true, "created"
    end
    return false, "创建宏失败"
end

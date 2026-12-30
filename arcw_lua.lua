local qLocalization = (function()
	local lib = {}

	local a = function(...)
		return ...
	end

	local state = {
		lang = Menu.Find and Menu.Find("SettingsHidden", "", "", "", "Main", "Language"),
		instances = {},
	}

	local setters = {
		ToolTip = "tooltip",
	}

	local helpers
	do
		helpers = {
			resolve = a(function(root, path)
				if type(path) ~= "string" or path == "" or path:sub(1, 1) == "." or path:sub(-1) == "." or path:find("..", 1, true) then
					return nil
				end

				for key in path:gmatch("[^.]+") do
					if type(root) ~= "table" then
						return nil
					end

					root = root[key]
				end

				if type(root) == "string" then return root end
				return nil
			end),

			is_object = a(function(value)
				return type(value) == "table" or type(value) == "userdata"
			end),

			has_method = a(function(object, name)
				return helpers.is_object(object) and type(object[name]) == "function"
			end),

			is_menu_object = a(function(value)
				return helpers.has_method(value, "Name") and helpers.has_method(value, "Type")
			end),

			is_list = a(function(value)
				if type(value) ~= "table" or #value == 0 then
					return false
				end

				for i = 1, #value do
					if type(value[i]) ~= "string" then
						return false
					end
				end

				return true
			end),

			is_indexed_list = a(function(object)
				return helpers.has_method(object, "List") and not helpers.has_method(object, "ListEnabled")
			end),
		}
	end

	function lib.new(translations)
		local languages = {}

		for i, name in ipairs(state.lang and state.lang.List and state.lang:List() or {}) do
			local code = name:match("%a+")
			if name:find("Русск",1,true) or name:find("русск",1,true) or name:find("РУССК",1,true) then code="ru" end
			if code then languages[i - 1] = code end
		end

		if not languages[1] then languages[1] = "ru" end

		local localization = {
			translations = translations,
			languages = languages,
			objects = {},
			targets = setmetatable({}, { __mode = "k" }),
		}

		local methods
		do
			methods = {
				get_language = a(function(language_index)
					if language_index == nil and state.lang then
						language_index = state.lang:Get()
					end

					local code = localization.languages[language_index]
					if not code then return "en" end
					if localization.translations[code] then return code end
					code = code:lower()
					if localization.translations[code] then return code end
					code = code:sub(1, 2)
					return localization.translations[code] and code or "en"
				end),

				localize = a(function(path, language_index)
					if type(path) ~= "string" then
						return path
					end

					local language = methods.get_language(language_index)

					return helpers.resolve(localization.translations[language], path)
						or helpers.resolve(localization.translations.en, path)
						or path
				end),

				has = a(function(path)
					if type(path) ~= "string" or path == "" then return false end
					for _, dictionary in pairs(localization.translations) do
						if helpers.resolve(dictionary, path) ~= nil then return true end
					end
					return false
				end),

				localize_items = a(function(items, language_index)
					local result, localized = {}, false

					for i = 1, #items do
						local value = items[i]

						if methods.has(value) then
							result[i] = methods.localize(value, language_index)
							localized = true
						else
							result[i] = value
						end
					end

					return result, localized
				end),

				apply = a(function(object, kind, path, language_index)
					if kind == "label" then
						if methods.has(path) then
							object:ForceLocalization(methods.localize(path, language_index))
						end
					elseif kind == "tooltip" then
						object:ToolTip(methods.localize(path, language_index))
					elseif kind == "items" then
						local value = object:Get()

						object:Update((methods.localize_items(path, language_index)))
						object:Set(value)
					end
				end),

				track = a(function(object, kind, path, apply_now)
					local record = localization.objects[object]

					if path == nil then
						if record then
							record[kind] = nil
							if next(record) == nil then localization.objects[object] = nil end
						end
						return
					end

					if record == nil then
						record = {}
						localization.objects[object] = record
					end

					record[kind] = path

					if apply_now then
						methods.apply(object, kind, path)
					end
				end),

				register = a(function(object, path)
					object = localization.targets[object] or object
					if type(path) ~= "string" or path == "" or not helpers.has_method(object, "ForceLocalization") then
						return
					end

					methods.track(object, "label", path, true)
				end),

				update = a(function(language_index)
					for object, record in pairs(localization.objects) do
						for kind, path in pairs(record) do
							methods.apply(object, kind, path, language_index)
						end
					end
				end),

				wrap = a(function(target, bind_self)
					if not helpers.is_object(target) then
						return target
					end
					target = localization.targets[target] or target

					local proxy

					proxy = setmetatable({}, {
						__index = function(_, key)
							local member = target[key]

							if type(member) ~= "function" then
								return member
							end

							return function(...)
								local args = table.pack(...)

								if bind_self and args[1] == proxy then
									table.move(args, 2, args.n, 1)
									args[args.n] = nil
									args.n = args.n - 1
								end

								if key == "Switch" and args.n < 2 then
									args[2] = false
									args.n = 2
								end

								local name_path, item_paths, setter_path
								local update_items = key == "Update" and helpers.is_indexed_list(target)

								if setters[key] then
									if methods.has(args[1]) then
										setter_path = args[1]
										args[1] = methods.localize(args[1])
									end
								else
									local name_index = bind_self and 1 or args.n

									if methods.has(args[name_index]) then
										name_path = args[name_index]
									end

									local items_index

									if key == "Combo" then
										items_index = 2
									elseif update_items then
										items_index = 1
									end

									if items_index ~= nil and helpers.is_list(args[items_index]) then
										local items, localized = methods.localize_items(args[items_index])

										if localized then
											item_paths = table.move(args[items_index], 1, #items, 1, {})
											args[items_index] = items
										end
									end
								end

								local results

								if bind_self then
									results = table.pack(member(target, table.unpack(args, 1, args.n)))
								else
									results = table.pack(member(table.unpack(args, 1, args.n)))
								end

								if setters[key] and args.n > 0 then
									methods.track(target, setters[key], setter_path, false)
								elseif update_items and args.n > 0 then
									methods.track(target, "items", item_paths, false)
									item_paths = nil
								end

								for i = 1, results.n do
									local result = results[i]

									if helpers.is_menu_object(result) then
										if name_path then
											methods.register(result, name_path)
										end

										if item_paths then
											methods.track(result, "items", item_paths, false)
											item_paths = nil
										end

										results[i] = methods.wrap(result, true)
									end
								end

								if item_paths then
									methods.track(target, "items", item_paths, false)
								end

								return table.unpack(results, 1, results.n)
							end
						end,

						__newindex = function(_, key, value)
							target[key] = value
						end,
					})

					localization.targets[proxy] = target
					return proxy
				end),
			}
		end

		state.instances[methods] = true

		return {
			GetLanguage = methods.get_language,

			Get = methods.localize,
			Localize = methods.localize,

			Update = methods.update,
			Register = methods.register,
			Unwrap = function(obj) return localization.targets[obj] or obj end,

			Wrap = methods.wrap,

			WrapLibrary = function(library)
				return methods.wrap(library, false)
			end,
		}
	end

	if state.lang then
		state.lang:SetCallback(function(this)
			local language_index = this:Get()

			for methods in pairs(state.instances) do
				methods.update(language_index)
			end
		end, true)
	end

	return lib
end)()

local Script = {}

local Journal = {limit=4096, maxBytes=524288, active=false, rows={}, first=1, count=0, bytes=0, dropped=0}
local function Try(fn, ...)
  if fn==nil then return nil end
  local ok, res = pcall(fn, ...)
  if ok then return res end
  if Journal.active and type(res)=="string" and Journal.last>=(Journal.nextError or -100) then
    Journal.nextError=Journal.last+1
    local line=res:match("arcw_lua%.lua:(%d+):")
    Journal.add(line and #line<=5 and "API error at line "..line or "API error")
  end
  return nil
end

local function Note(fmt, ...)
  if not Journal.active then return end
  local line = Try(string.format,fmt,...) or "log format error"
  Journal.add(line)
end

function Journal.clear()
  Journal.rows,Journal.first,Journal.count,Journal.bytes,Journal.dropped={},1,0,0,0
  Journal.slot,Journal.origin,Journal.last,Journal.nextWrite,Journal.nextState=nil,nil,nil,nil,nil
  Journal.active,Journal.dirty=false,false
  Journal.main,Journal.nextHit,Journal.nextError=nil,nil,nil
end

function Journal.elapsed(now)
  return math.max(0,now-(Journal.origin or now))
end

function Journal.add(line)
  local now=Journal.elapsed(Journal.last or 0)
  line=string.format("[%9.3f] %s",now,line:gsub("[\r\n]"," "):sub(1,2400))
  while Journal.count>=Journal.limit or Journal.bytes+#line>Journal.maxBytes do
    local k=Journal.first
    Journal.bytes=Journal.bytes-#Journal.rows[k]
    Journal.rows[k]=nil
    Journal.first=k%Journal.limit+1
    Journal.count=Journal.count-1
    Journal.dropped=Journal.dropped+1
  end
  Journal.rows[(Journal.first+Journal.count-1)%Journal.limit+1]=line
  Journal.bytes=Journal.bytes+#line
  Journal.count=Journal.count+1
  Journal.dirty=true
end

function Journal.persist(text)
  if not db then return false end
  local slot=Journal.slot or (db.arcw_lua_latest=="a" and "b" or "a")
  local key="arcw_lua_"..slot
  db[key]=text
  if db[key]~=text then return false end
  db.arcw_lua_latest=slot
  Journal.slot=slot
  return db.arcw_lua_latest==slot
end

function Journal.save(reason)
  if Journal.count==0 then return false end
  local lines={string.format("arcw_lua v2 | elapsed=%.3f | lines=%d | dropped=%d | %s",
    Journal.elapsed(Journal.last or 0),Journal.count,Journal.dropped,reason)}
  for i=0,Journal.count-1 do lines[i+2]=Journal.rows[(Journal.first+i-1)%Journal.limit+1] end
  local ok=Try(Journal.persist,table.concat(lines,"\n"))==true
  if ok then Journal.dirty=false end
  Journal.nextWrite=(Journal.last or 0)+30
  return ok
end
function Journal.finish(reason)
  if Journal.active then
    Note("session end %s",reason)
    Journal.save(reason)
  end
  Journal.clear()
end
function Journal.start(now)
  Journal.active,Journal.last,Journal.origin=true,now,now
  Journal.nextWrite=now+30
  Note("arcw_lua session start")
end

local atan2 = math.atan2 or math.atan
local toInteger = math.tointeger or function(v)
  local n = tonumber(v)
  if n and n % 1 == 0 then return n end
end
local Spec = {}
Spec.ARC          = "npc_dota_hero_arc_warden"
Spec.DOUBLE_MOD   = "modifier_arc_warden_tempest_double"
Spec.FIELD        = "arc_warden_magnetic_field"
Spec.LATENCY      = 0.09
Spec.SPARK_ARM    = 1.5
Spec.SPARK_SEARCH = 375
Spec.SPARK_RANGE  = 2000
Spec.FIELD_RADIUS = 300
Spec.FIELD_LASTS  = 4.0
Spec.TEMPEST_NEAR = 1200

Spec.IMMEDIATE = 2048
local OrderControl = { minMs = 10, stableMs = 20, speculative = 0.050 }

local ECHO = { n = 0 }

Spec.SAVE_KEYS = {
  "item_magic_stick", "item_magic_wand", "item_holy_locket", "item_faerie_fire",
  "item_essence_ring", "item_mekansm", "item_guardian_greaves", "item_cheese",
  "item_pavise", "item_solar_crest", "item_glimmer_cape", "item_pipe", "item_crimson_guard",
  "item_satanic", "item_bloodstone", "item_black_king_bar", "item_minotaur_horn",
  "item_ghost", "item_crellas_crozier", "item_ethereal_blade", "item_cyclone", "item_wind_waker",
  "item_manta", "item_lotus_orb", "item_blade_mail", "item_disperser", "item_heavy_blade",
  "item_polliwog_charm", "item_seeds_of_serenity", "item_ash_legion_shield",
  "item_idol_of_screeauk", "item_metamorphic_mandible"
}
Spec.SAVE_INDEX={}
for i,name in ipairs(Spec.SAVE_KEYS) do Spec.SAVE_INDEX[name]=i end
Spec.HOLDS = {
  { name = "item_sheepstick",    hold = 2.8, range = 800 },
  { name = "item_rod_of_atos",   hold = 2.0, range = 1100 },
  { name = "item_gungir",        hold = 2.0, range = 1100, point = true },
  { name = "item_abyssal_blade", hold = 1.6, range = 150, pierces = true },
}

Spec.LINKEN_POP = { "item_medallion_of_courage", "item_crippling_crossbow", "item_diffusal_blade", "item_disperser",
                     "item_heavens_halberd", "item_rod_of_atos", "item_harpoon", "item_orchid",
                     "item_dagon_5", "item_dagon_4", "item_dagon_3", "item_dagon_2", "item_dagon",
                     "item_ethereal_blade", "item_bloodthorn", "item_abyssal_blade", "item_sheepstick" }
Spec.DEBUFFS = {
  { "item_diffusal_blade", 600 }, { "item_disperser", 600 },
  { "item_heavens_halberd", 750 }, { "item_medallion_of_courage", 1000 }, { "item_crippling_crossbow", 650 },
  { "item_essence_distiller", 1000 }, { "item_spirit_vessel", 750, soul = true }, { "item_urn_of_shadows", 750, soul = true },
}
Spec.AMPS   = { { "item_veil_of_discord", 850 }, { "item_jidi_pollen_bag", 850 } }
Spec.ETHEREAL_MOD, Spec.ETHEREAL_SPEED = "modifier_item_ethereal_blade_ethereal", 1275
Spec.NUKES  = { { "item_dagon_5", 820, true }, { "item_dagon_4", 790, true },
                 { "item_dagon_3", 760, true }, { "item_dagon_2", 730, true }, { "item_dagon", 700, true },
                 { "item_shivas_guard", 700 }, { "item_blood_grenade", 900 } }
Spec.BLINKS = { { "item_blink", 1200 }, { "item_overwhelming_blink", 1200 }, { "item_swift_blink", 1200 },
                 { "item_arcane_blink", 1400 } }

Spec.BUFFS = {
  { "item_manta", "manta" },
  { "item_ancient_janggo", "hitting" }, { "item_boots_of_bearing", "hitting" },
  { "item_dagger_of_ristul", "hitting" }, { "item_flayers_bota", "hitting" },
  { "item_riftshadow_prism", "hitting" }, { "item_phase_boots", "chase" },
  { "item_mjollnir", "focused", self = true },
  { "item_kobold_cup", "kobold" }, { "item_spider_legs", "spider" },
  { "item_demonicon", "demonicon" },
}

local ui = {}
local configReport

local localization = qLocalization.new({
  en = {
    ["arcw item saves"] = "arcw item saves",
    ["arcw_aid_h"] = "Auto-save main hero",
    ["arcw_aid_d"] = "Auto-save Double",
    ["arcw_aid_items_h"] = "Hero save items",
    ["arcw_aid_items_d"] = "Double save items",
    ["arcw_aid_hp_h"] = "Hero HP threshold (%)",
    ["arcw_aid_hp_d"] = "Double HP threshold (%)",
    ["arcw_aid_tip"] = "Active outside combo. Drag icons to set priority. Uses the first available item before a predicted threshold crossing or when HP reaches the threshold.",
    ["arcw_pike_chase"] = "Double chases with Hurricane Pike",
    ["arcw_pike_tip"] = "The Double pushes itself toward a distant combo target when facing it. The Pike may be unavailable for retreat.",
    ["arcw_omni_gear"] = "Omnislash settings",
    ["arcw_omni_radius"] = "Radius around Juggernaut",
    ["arcw_threat_radius"] = "Radius from main hero",
    ["arcw_push_group"] = "Pike and Force Staff",
    ["arcw_ally_group"] = "Ally protection",
    ["arcw_target_group"] = "Target selection",
    ["arcw_summon_group"] = "Summon and control",
    ["arcw_ability_group"] = "Abilities",
    ["arcw_general"] = "General",
    ["arcw_main_group"] = "Main hero",
    ["arcw_clone_group"] = "Tempest Double",
    ["arcw_item_rules"] = "Item rules",
    ["arcw_magnetic"] = "Magnetic Field",
    ["arcw_speed"] = "Order timing",
    ["arcw_lbreak"] = "Double vs Linken’s Sphere",
    ["arcw_lbreak_tip"] = "Against Linken's, the Double opens with enabled Blink, then Bloodthorn or Orchid and Hex before spells. If needed, the hero breaks the shield. Flux is the fallback.",
    ["arcw_escape"] = "Auto save with Pike or Force Staff",
    ["arcw_escape_tip"] = "Main combo only. Retreat if the estimated time to kill the main hero is at least 25% shorter than your combined time to kill the enemy.",
    ["arcw_force"] = "Force a save",
    ["arcw_force_tip"] = "Press once to retreat without waiting for the damage comparison.",
    ["arcw_direction"] = "Retreat direction",
    ["arcw_home"] = "Allied fountain",
    ["arcw_mouse"] = "Cursor",
    ["arcw_away"] = "Directly away from enemy",
    ["arcw_tip_enabled"] = "Enables combos, saves and visuals.",
    ["arcw_tip_double"] = "Summons the Double in combo when needed and ready.",
    ["arcw_tip_tdAtTarget"] = "On summons near the enemy within range on walkable ground. Off summons beside the main hero.",
    ["arcw_tip_mainItems"] = "Select and reorder main items. Put Ethereal Blade before Dagon to amplify it.",
    ["arcw_tip_cloneItems"] = "The Double has its own order. Select Ethereal Blade before Dagon to pair them.",
    ["arcw_tip_smartCombo"] = "Reserves items against selected ultimates within the chosen radius for 6 seconds. Includes recent Umbrella positions. Casts only on visible enemies.",
    ["arcw_tip_chase"] = "Uses Blink to follow a retreating target.",
    ["arcw_tip_sparkH"] = "Anticipates target casts, movement and incoming allied control for Spark.",
    ["arcw_tip_sparkD"] = "The Double accounts for target casts, incoming allied control and the previous Spark.",
    ["arcw_tip_cField"] = "Allows combo fields. Defensive casts have separate settings.",
    ["arcw_tip_closePair"] = "Both fields overlap on the main hero. Set the trigger distance in the gear menu.",
    ["arcw_tip_lens"] = "Holds the intersection while the combo key is down and the target is in attack range.",
    ["arcw_tip_units"] = "Illusions and controlled units attack the combo target.",
    ["arcw_tip_lotus"] = "Skips targeted casts into active Lotus Orb reflection.",
    ["arcw_tip_fast"] = "Uses fast order submission in Umbrella.",
    ["arcw_tip_direct"] = "Issues orders without changing selection.",
    ["arcw_tip_guard"] = "Checks the available Umbrella order budget.",
    ["arcw_tip_aField"] = "Protects the main hero with a field. Against Blade Mail the Double fights Legion and tries two fields after Duel.",
    ["arcw_tip_omniSave"] = "Holds the field edge. Tries two fields if a Juggernaut ally is within the selected radius, including recent Umbrella positions.",
    ["arcw_tip_reserveDuel"] = "Saves fields when Legion Commander has Duel ready within 1500.",
    ["arcw_nightmare"] = "Illusions and Double take Nightmare",
    ["arcw_tip_nightmareSave"] = "An illusion or the active Double attacks the main hero to take an enemy Nightmare. A reachable illusion gets priority at similar distance, even outside combo.",
    ["arcw_tip_channelSave"] = "A free hero or Double tries to interrupt Dismember on an ally.",
    ["arcw_tip_sharpSave"] = "The Double tries to intercept Sharpshooter for an ally.",
    ["arcw_tip_hookSave"] = "The Double tries to intercept Meat Hook for an ally.",
    ["arcw_tip_linesOnly"] = "Hides labels and circles, keeping enabled arrows.",
    ["arcw_tip_targetVisual"] = "Highlights the target when lines-only mode is off.",
    ["arcw_tip_targetLine"] = "Red arrows connect attacking heroes to their target.",
    ["arcw_tip_saveLine"] = "A green arrow shows the Double’s rescue destination.",
    ["arcw_tip_targetPredict"] = "Marks the last confirmed Spark location until it arms, then shows target movement.",
    ["arcw_tip_cloneStatus"] = "Shows the Double’s action above its health bar when labels are visible.",
    ["arcw_reserve"] = "Ultimate reserve",
    ["arcw_spells"] = "Dangerous ultimates",
    ["arcw_locks"] = "Items to reserve",
    ["arcw_help_locks"] = "Only selected items enabled for the main hero are reserved. Hex against dispels, otherwise Bloodthorn or Orchid.",
    ["arcw_help_spells"] = "Disable an icon to ignore that ultimate, including copied spells.",
    ["arcw_lists_missing"] = "Reserve lists unavailable",
    ["arcw_fields"] = "Overlapping fields",
    ["arcw_distance"] = "Enemy distance to trigger fields",
    ["arcw_transfers"] = "Linken’s first, then Mjollnir when in range. The Double keeps Mjollnir for the main hero.",
    ["arcw_invis_tip"] = "Select Shadow Blade or Silver Edge to open with an invisibility hit. Drag other items to reorder. Blink and Dagon include upgrades. Nullifier requires a recognized dispellable defense.",
    ["arcw_main_items_tip"] = "Select Shadow Blade or Silver Edge to open with an invisibility hit. Drag other items to reorder. Blink and Dagon include upgrades. Nullifier requires a recognized dispellable defense. With Blink deselected and ready, the hero waits for your Blink before using Bloodthorn, Orchid or Hex against active Linken’s.",
    ["arcw_report"] = "Prepare troubleshooting report",
    ["arcw_reopen"] = "Previous report",
    ["arcw_no_data"] = "No report yet. Click in a match.",
    ["arcw_report_tip"] = "Click just after the issue. Includes up to 160 events from the last 30 seconds when recording. Share only the report panel.",
    ["arcw_report_target"] = "Target status",
    ["arcw_pinned"] = "Report saved in Umbrella",
    ["arcw_local_only"] = "Storage unavailable. Take a screenshot.",
    ["arcw_screen"] = "Crop the screenshot to these lines",
    ["arcw_quiet"] = "No recent casts or errors",
    ["arcw_now_only"] = "Logs off. Current state only.",
    ["arcw_debug"] = "Debug",
    ["arcw_main"] = "Main items",
    ["arcw_clone"] = "Double items",
    ["arcw_main_order"] = "Main item order",
    ["arcw_clone_order"] = "Double item order",
    ["arcw_flux"] = "Flux in sequence",
    ["arcw_flux_help"] = "Main first, then Double as Flux expires. Disable to allow both in one tick.",
    ["arcw_save_line"] = "Green Double rescue arrow",
    ["arcw_record"] = "Script logs",
    ["arcw_record_tip"] = "Only local events, relative times and cast results. No match ID or automatic upload.",
    ["arcw_export"] = "Save match log",
    ["arcw_info"] = "Recording off",
    ["arcw_on"] = "Recording match",
    ["arcw_ok"] = "Snapshot saved in db",
    ["arcw_fail"] = "Local storage unavailable",
    ["arcw_empty"] = "Enable script logs first",
    ["arcw_order_fail"] = "Item ordering unavailable",
    ["arcw_export_tip"] = "Save locally. Share only the report from the report button. Never send the whole database or debug.log.",
    ["Omnislash: field edge or two fields with enemy support (1000)"] = "Omnislash protection",
    ["Smart combo: reserve Hex or silence for threats (3000 / 6s)"] = "Reserve for dangerous ultimates",
    ["Double intercepts Sharpshooter for allies"] = "Double intercepts Sharpshooter for allies",
    ["Interrupt Dismember on allies with a free body"] = "Interrupt Dismember on allies with a free body",
    ["Auto"] = "Auto",
    ["Enabled"] = "Enabled",
    ["Disabled"] = "Disabled",
    ["Combo key"] = "Combo key",
    ["Target radius around cursor"] = "Target radius around cursor",
    ["Target"] = "Target",
    ["Tempest Double first"] = "Tempest Double first",
    ["Double keeps fighting after combo key release (s)"] = "Double keeps fighting after combo key release (s)",
    ["Tempest Double next to the target (not recommended)"] = "Summon near enemy",
    ["Blink in"] = "Blink in",
    ["Double: Blink in"] = "Double: Blink in",
    ["Double chases with Blink"] = "Double chases with Blink",
    ["Hero: Manta in combo"] = "Hero: Manta in combo",
    ["Hero: Spark Wraith in combo"] = "Main Spark",
    ["Double: Spark Wraith in combo"] = "Double Spark",
    ["Overlapping fields on hero (enemy within 500)"] = "Overlapping fields on main hero",
    ["Distance to field edge (0 = auto)"] = "Distance to field edge (0 = auto)",
    ["Magnetic Field in combo (off: the combo casts none)"] = "Combo fields",
    ["Hero stays in the fields' overlap (no walk out after the target)"] = "Hold the intersection",
    ["Double: Manta in combo"] = "Double: Manta in combo",
    ["Double combo key"] = "Double combo key",
    ["Illusions and units join"] = "Illusions and units join",
    ["No targeted casts into Lotus Orb"] = "No targeted casts into Lotus Orb",
    ["Fast orders (no Umbrella delays)"] = "Fast orders",
    ["Gap between orders to one unit (ms)"] = "Gap between orders to one unit (ms)",
    ["Direct orders (no selection switch)"] = "Direct orders",
    ["Umbrella order-spam guard"] = "Umbrella order-spam guard",
    ["Save main hero"] = "Save",
    ["Auto-save main hero in Duel (Blade Mail: combo, then two fields)"] = "Duel protection",
    ["Reserve combo fields if Duel is ready within 1500"] = "Reserve combo fields if Duel is ready within 1500",
    ["Double: transfer Linken's Sphere to main hero on cooldown"] = "Transfer Linken’s and Mjollnir",
    ["manual control"] = "manual control",
    ["orders blocked"] = "orders blocked",
    ["Visuals"] = "Visuals",
    ["Highlight combo target"] = "Highlight combo target",
    ["Line to combo target"] = "Red combo target arrows",
    ["Show predicted target position"] = "Show predicted target position",
    ["Double status above its health bar"] = "Double status above its health bar",
    ["Only target lines"] = "Only target lines",
    ["Double saves from Pudge's hook"] = "Double saves from Pudge's hook",
    ["Nearest to cursor (switches)"] = "Nearest to cursor (switches)",
    ["Nearest to cursor, locked"] = "Nearest to cursor, locked",
  },
  ru = {
    ["arcw item saves"] = "arcw сейв предметы",
    ["arcw_aid_h"] = "Автосейв мейна",
    ["arcw_aid_d"] = "Автосейв клона",
    ["arcw_aid_items_h"] = "Предметы для спасения мейна",
    ["arcw_aid_items_d"] = "Предметы для спасения клона",
    ["arcw_aid_hp_h"] = "Порог HP мейна (%)",
    ["arcw_aid_hp_d"] = "Порог HP клона (%)",
    ["arcw_aid_tip"] = "Работает и вне комбо. Перетащи иконки для смены приоритета. Первый доступный предмет сработает при прогнозируемом падении HP до порога или при его достижении.",
    ["arcw_pike_chase"] = "Клон догоняет с Hurricane Pike",
    ["arcw_pike_tip"] = "Клон толкает себя к цели вне радиуса атаки, когда смотрит на неё. После этого Pike может быть недоступна для отступления.",
    ["arcw_omni_gear"] = "Сейв от Omnislash",
    ["arcw_omni_radius"] = "Радиус вокруг Juggernaut",
    ["arcw_threat_radius"] = "Радиус от мейна",
    ["arcw_push_group"] = "Пика и Форс",
    ["arcw_ally_group"] = "Защита союзников",
    ["arcw_target_group"] = "Выбор цели",
    ["arcw_summon_group"] = "Призыв и управление",
    ["arcw_ability_group"] = "Способности",
    ["arcw_general"] = "Управление",
    ["arcw_main_group"] = "Основной герой",
    ["arcw_clone_group"] = "Клон",
    ["arcw_item_rules"] = "Правила предметов",
    ["arcw_magnetic"] = "Магнитные поля",
    ["arcw_speed"] = "Скорость команд",
    ["arcw_lbreak"] = "Клон против Линки",
    ["arcw_lbreak_tip"] = "Против Линки клон сначала использует включённый Blink, затем Bloodthorn или Orchid и Hex. Если клон не может сбить Линку, помогает мейн. В крайнем случае используется Flux.",
    ["arcw_escape"] = "Автосейв пикой или Форсом",
    ["arcw_escape_tip"] = "Только в основном комбо. Отступает, если по оценке враг убьёт мейна минимум на 25% быстрее, чем мейн и клон убьют врага.",
    ["arcw_force"] = "Принудительный сейв",
    ["arcw_force_tip"] = "Одно нажатие запускает сейв независимо от прогноза урона.",
    ["arcw_direction"] = "Направление сейва",
    ["arcw_home"] = "К своему фонтану",
    ["arcw_mouse"] = "К курсору",
    ["arcw_away"] = "На 180° от врага",
    ["arcw_tip_enabled"] = "Включает комбо, сейвы и визуальные подсказки.",
    ["arcw_tip_double"] = "Призывает клона в комбо, если он нужен и ульт готов.",
    ["arcw_tip_tdAtTarget"] = "Включи для призыва вплотную к врагу. На расстоянии клон ждёт возможности начать с Flux или контроля, при необходимости через Blink. Выключи для призыва рядом с мейном.",
    ["arcw_tip_mainItems"] = "Выбери и перетащи предметы мейна. Для усиления Dagon поставь Ethereal Blade раньше него.",
    ["arcw_tip_cloneItems"] = "Порядок клона независим. Для связки выбери Ethereal Blade перед Dagon.",
    ["arcw_tip_smartCombo"] = "Бережёт предметы против выбранных ультов. Учитывает видимых врагов и последние позиции Umbrella в заданном радиусе за 6 секунд. Кастует только по видимой цели.",
    ["arcw_tip_chase"] = "Позволяет клону догнать отходящую цель с помощью Blink.",
    ["arcw_tip_sparkH"] = "Мейн учитывает движение, касты цели, ожидаемый контроль и замедления от союзных снарядов.",
    ["arcw_tip_sparkD"] = "Клон учитывает касты цели, контроль мейна, союзные снаряды и предыдущую Spark.",
    ["arcw_tip_cField"] = "Разрешает поля в комбо. Отдельные сейвы настраиваются в разделе «Сейв».",
    ["arcw_tip_closePair"] = "Оба поля пересекаются на мейне. Шестерёнка задаёт дистанцию до врага для срабатывания.",
    ["arcw_tip_lens"] = "Удерживает мейна на пересечении, пока зажато комбо и цель в дальности атаки.",
    ["arcw_tip_units"] = "Иллюзии и подконтрольные юниты атакуют цель комбо.",
    ["arcw_tip_lotus"] = "Пропускает направленные заклинания и предметы при активном отражении Lotus Orb.",
    ["arcw_tip_fast"] = "Использует быстрый режим отправки приказов Umbrella.",
    ["arcw_tip_direct"] = "Отдаёт приказ конкретному юниту без смены выделения.",
    ["arcw_tip_guard"] = "Учитывает доступный лимит приказов Umbrella.",
    ["arcw_tip_aField"] = "Клон защищает мейна полем. При Blade Mail атакует Legion и после Duel пытается поставить два поля.",
    ["arcw_tip_omniSave"] = "Ставит мейна на край поля. Если в выбранном радиусе от Juggernaut есть его союзник, пытается поставить два поля. Учитывает последние позиции Umbrella.",
    ["arcw_tip_reserveDuel"] = "Сохраняет поля, когда в радиусе 1500 есть Legion Commander с готовой Duel.",
    ["arcw_nightmare"] = "Сейв от сна Бейна",
    ["arcw_tip_nightmareSave"] = "Иллюзия или клон атакует мейна, чтобы забрать вражеский Nightmare. При близкой дистанции приоритет у иллюзии, если она успеет. Работает и вне комбо.",
    ["arcw_tip_channelSave"] = "Свободный герой или клон пытается прервать Dismember на союзнике.",
    ["arcw_tip_sharpSave"] = "Клон пытается перекрыть траекторию Sharpshooter к союзнику.",
    ["arcw_tip_hookSave"] = "Клон пытается перехватить Meat Hook на пути к союзнику.",
    ["arcw_tip_linesOnly"] = "Скрывает подписи и окружности, оставляя включённые стрелки.",
    ["arcw_tip_targetVisual"] = "Выделяет цель комбо на экране, если выключен режим «Только линии».",
    ["arcw_tip_targetLine"] = "Красная стрелка ведёт от атакующего героя к цели комбо.",
    ["arcw_tip_saveLine"] = "Зелёная стрелка показывает точку, куда клон идёт для сейва.",
    ["arcw_tip_targetPredict"] = "До активации Spark показывает точку её постановки. В остальное время отмечает направление движения цели.",
    ["arcw_tip_cloneStatus"] = "Показывает действие клона над его полосой здоровья, когда включены подписи.",
    ["arcw_reserve"] = "Резерв против ультов",
    ["arcw_spells"] = "Опасные ультимейты",
    ["arcw_locks"] = "Предметы для резерва",
    ["arcw_help_locks"] = "Резервируются только выбранные предметы, разрешённые мейну. Против развеивания приоритет у Hex, иначе у Bloodthorn или Orchid.",
    ["arcw_help_spells"] = "Сними выбор с иконки, чтобы игнорировать этот ульт, включая его копии.",
    ["arcw_lists_missing"] = "Списки резерва недоступны",
    ["arcw_fields"] = "Два поля",
    ["arcw_distance"] = "Радиус срабатывания полей",
    ["arcw_transfers"] = "Сначала Линка, затем Mjollnir в радиусе каста. Клон бережёт Mjollnir для мейна.",
    ["arcw_invis_tip"] = "Выбери Shadow Blade или Silver Edge для первого удара из невидимости. Другие предметы можно перетаскивать. Blink и Dagon включают улучшения. Nullifier требует распознанной развеиваемой защиты.",
    ["arcw_main_items_tip"] = "Выбери Shadow Blade или Silver Edge для первого удара из невидимости. Другие предметы можно перетаскивать. Blink и Dagon включают улучшения. Nullifier требует распознанной развеиваемой защиты. Если Blink выключен и готов, против активной Линки мейн ждёт твоего прыжка перед Bloodthorn, Orchid и Hex.",
    ["arcw_report"] = "Собрать отчёт",
    ["arcw_reopen"] = "Предыдущий отчёт",
    ["arcw_no_data"] = "Отчёта нет. Нажми в матче.",
    ["arcw_report_tip"] = "Нажми сразу после проблемы. При включённой записи попадут до 160 событий за последние 30 секунд. Отправляй только область отчёта.",
    ["arcw_report_target"] = "Статус цели",
    ["arcw_pinned"] = "Отчёт сохранён в Umbrella",
    ["arcw_local_only"] = "Нет записи в базу. Сделай скриншот.",
    ["arcw_screen"] = "Обрежь скриншот до этих строк",
    ["arcw_quiet"] = "Нет недавних кастов или ошибок",
    ["arcw_now_only"] = "Логи выкл. Только текущие данные",
    ["arcw_debug"] = "Отладка",
    ["arcw_main"] = "Предметы мейна",
    ["arcw_clone"] = "Предметы клона",
    ["arcw_main_order"] = "Порядок предметов мейна",
    ["arcw_clone_order"] = "Порядок предметов клона",
    ["arcw_flux"] = "Flux по очереди",
    ["arcw_flux_help"] = "Сначала мейн, затем клон к концу эффекта. Выключи, чтобы разрешить два Flux за один тик.",
    ["arcw_save_line"] = "Зелёная стрелка сейва клона",
    ["arcw_record"] = "Логи скрипта",
    ["arcw_record_tip"] = "Локальная запись событий, относительного времени и результатов кастов. Без ID матча и автоматической отправки.",
    ["arcw_export"] = "Выгрузить лог матча",
    ["arcw_info"] = "Запись выключена",
    ["arcw_on"] = "Идёт запись матча",
    ["arcw_ok"] = "Снимок записан в db",
    ["arcw_fail"] = "Локальное хранилище недоступно",
    ["arcw_empty"] = "Сначала включи логи скрипта",
    ["arcw_order_fail"] = "Сортировка недоступна",
    ["arcw_export_tip"] = "Сохраняет журнал локально. Для отправки нажми «Собрать отчёт». Не отправляй всю базу или debug.log.",
    ["Omnislash: field edge or two fields with enemy support (1000)"] = "Сейв от Omnislash",
    ["Smart combo: reserve Hex or silence for threats (3000 / 6s)"] = "Резерв против опасных ультов",
    ["Double intercepts Sharpshooter for allies"] = "Двойник перехватывает Sharpshooter для союзников",
    ["Interrupt Dismember on allies with a free body"] = "Свободное тело прерывает Dismember на союзнике",
    ["Auto"] = "Авто",
    ["Enabled"] = "Включено",
    ["Disabled"] = "Выключено",
    ["Combo key"] = "Кнопка комбо",
    ["Target radius around cursor"] = "Радиус у курсора",
    ["Target"] = "Цель",
    ["Tempest Double first"] = "Сначала Tempest Double",
    ["Double keeps fighting after combo key release (s)"] = "Бой после отпускания комбо, с",
    ["Tempest Double next to the target (not recommended)"] = "Клон у врага",
    ["Blink in"] = "Блинк на вход (герой)",
    ["Double: Blink in"] = "Блинк на вход (клон)",
    ["Double chases with Blink"] = "Клон догоняет блинком",
    ["Hero: Manta in combo"] = "Манта в комбо (герой)",
    ["Hero: Spark Wraith in combo"] = "Spark мейна",
    ["Double: Spark Wraith in combo"] = "Spark клона",
    ["Overlapping fields on hero (enemy within 500)"] = "Два поля под героем",
    ["Distance to field edge (0 = auto)"] = "Запас до края поля (0 = авто)",
    ["Magnetic Field in combo (off: the combo casts none)"] = "Поля в комбо",
    ["Hero stays in the fields' overlap (no walk out after the target)"] = "Удерживать пересечение",
    ["Double: Manta in combo"] = "Манта в комбо (клон)",
    ["Double combo key"] = "Кнопка комбо клона",
    ["Illusions and units join"] = "Иллюзии и юниты бьют цель",
    ["No targeted casts into Lotus Orb"] = "Не кастовать в Lotus Orb",
    ["Fast orders (no Umbrella delays)"] = "Быстрые приказы",
    ["Gap between orders to one unit (ms)"] = "Пауза между приказами, мс",
    ["Direct orders (no selection switch)"] = "Прямые приказы",
    ["Umbrella order-spam guard"] = "Страховка Umbrella от спама приказов",
    ["Save main hero"] = "Сейв",
    ["Auto-save main hero in Duel (Blade Mail: combo, then two fields)"] = "Сейв от Duel",
    ["Reserve combo fields if Duel is ready within 1500"] = "Беречь поля против Duel",
    ["Double: transfer Linken's Sphere to main hero on cooldown"] = "Передавать Линку и Mjollnir",
    ["manual control"] = "ручное управление",
    ["orders blocked"] = "Umbrella блокирует приказы",
    ["Visuals"] = "Визуалы",
    ["Highlight combo target"] = "Выделять цель комбо",
    ["Line to combo target"] = "Красные стрелки к цели комбо",
    ["Show predicted target position"] = "Показывать прогноз позиции цели",
    ["Double status above its health bar"] = "Статус клона над полоской здоровья",
    ["Only target lines"] = "Только линия к цели",
    ["Double saves from Pudge's hook"] = "Клон спасает от хука Пуджа",
    ["Nearest to cursor (switches)"] = "У курсора (переключается)",
    ["Nearest to cursor, locked"] = "У курсора, фиксированная",
  },
})
local langRu
local buildMenu, applyLanguage
local on
local Plan={keys={},index={},main={},clone={}}
Plan.aidH={keys=Spec.SAVE_KEYS,index=Spec.SAVE_INDEX}
Plan.aidD={keys=Spec.SAVE_KEYS,index=Spec.SAVE_INDEX}
function Plan.key(n)
  if n=="item_dagon" or n:find("^item_dagon_%d$") then return "item_dagon" end
  if n=="item_swift_blink" or n=="item_overwhelming_blink" or n=="item_arcane_blink" then return "item_blink" end
  return n
end
do
  local function add(n)
    n=Plan.key(n)
    if not Plan.index[n] then
      Plan.keys[#Plan.keys+1]=n
      Plan.index[n]=#Plan.keys
    end
  end
  for _,n in ipairs({"item_silver_edge","item_invis_sword","item_sheepstick","item_orchid","item_blink","item_harpoon","item_bloodthorn"}) do add(n) end
  for _,entry in ipairs(Spec.HOLDS) do add(entry.name) end
  add("item_nullifier")
  for _,list in ipairs({Spec.DEBUFFS,Spec.AMPS}) do for _,entry in ipairs(list) do add(entry[1]) end end
  add("item_ethereal_blade")
  for _,list in ipairs({Spec.NUKES,Spec.BUFFS}) do for _,entry in ipairs(list) do add(entry[1]) end end
  add("item_hand_of_midas")
end

Journal.actions={
  arc_warden_flux=true,arc_warden_magnetic_field=true,arc_warden_spark_wraith=true,arc_warden_tempest_double=true,
  item_force_staff=true,item_hurricane_pike=true,item_sphere=true,item_mjollnir=true
}
for _,key in ipairs(Spec.LINKEN_POP) do Journal.actions[key]=true end
function Journal.action(key)
  if type(key)=="string" and (Journal.actions[key] or Spec.SAVE_INDEX[key] or Plan.index[Plan.key(key)]) then return key end
  return "other"
end

function Journal.value(v)
  if type(v)=="boolean" or type(v)=="number" then return tostring(v) end
  return "-"
end

function Plan.read(p)
  if not p.widget then return end
  local list=Try(p.widget.ListEnabled,p.widget)
  if type(list)=="table" and p.widget.List then
    local full=Try(p.widget.List,p.widget)
    if type(full)=="table" and #full>=#list then
      local active,ordered={},{}
      for _,n in ipairs(list) do active[n]=true end
      for _,n in ipairs(full) do if active[n] then ordered[#ordered+1]=n end end
      if #ordered==#list then list=ordered end
    end
  end
  if type(list)~="table" then return end
  if p.order and #list==#p.order then
    local same=true
    for i,n in ipairs(list) do if n~=p.order[i] then same=false break end end
    if same then return end
  end
  local rank,order,prev,custom={},{},0,false
  for _,n in ipairs(list) do
    local i=(p.index or Plan.index)[n]
    if i and not rank[n] then
      order[#order+1]=n
      rank[n]=#order
      if i<prev then custom=true end
      prev=i
    end
  end
  if #list>0 and #order==0 then return end
  p.rank,p.order,p.custom=rank,order,custom
end

function Plan.menu(group,p,title)
  local entries={}
  for _,n in ipairs(p.keys or Plan.keys) do
    entries[#entries+1]={n,"panorama/images/items/"..n:sub(6).."_png.vtex_c",true}
  end
  p.widget,p.order,p.rank,p.custom=nil,nil,nil,nil
  if not group.MultiSelect then return end
  local w=Try(function() return group:MultiSelect(title,entries,false) end)
  if not w then return end
  p.widget=localization.Unwrap(w)
  Try(p.widget.DragAllowed,p.widget,true)
  Try(function() w:ToolTip(p.index and "arcw_aid_tip" or p==Plan.main and "arcw_main_items_tip" or "arcw_invis_tip") end)
  Plan.read(p)
  if p.widget.SetCallback then
    Try(p.widget.SetCallback,p.widget,function() Plan.read(p) end,false)
  end
end
function Plan.refresh(now,held)
  if not held then Plan.held=false return end
  if not Plan.held or not Plan.at or now<Plan.at or now-Plan.at>=0.35 then
    Plan.held,Plan.at=true,now
    Plan.read(Plan.main)
    Plan.read(Plan.clone)
  end
end
function Plan.allows(p,n)
  if p and p.index then return p.rank and p.rank[n]~=nil or false end
  if Spec.SAVE_INDEX[n] and not Plan.index[n] then return false end
  if not p then return true end
  if p.toggle and not on(p.toggle) then return false end
  if not p.rank then return true end
  local k=Plan.key(n)
  return not Plan.index[k] or p.rank[k]~=nil
end
function Plan.forUnit(u)
  if not Plan.actor then return end
  if u==Plan.actor then return Plan.current end
  if u==Plan.partner then return Plan.current==Plan.main and Plan.clone or Plan.main end
end
function Plan.flag(p,n,g,title)
  if not p.widget or not p.rank then return Try(function() return g:Switch(title,true) end) end
  return {
    Get=function() return not p.rank or p.rank[n]~=nil end,
    Set=function(_,v)
      Try(p.widget.Set,p.widget,n,v)
      Plan.read(p)
    end
  }
end
function Plan.gear(widget,key,parent)
  if widget and widget.Gear then
    local gear=Try(widget.Gear,widget,key)
    if gear then return gear end
  end
  return parent
end
local function tr(text) return localization.Get(text) end
do
local UI = localization.WrapLibrary(Menu)
local TARGET_EN = { "Nearest to cursor (switches)", "Nearest to cursor, locked" }
local function page(name)
  return Try(UI.Create,"Heroes","Hero List","Arc Warden",name)
    or Try(UI.Create,"Scripts","Utility","arcw_lua",name)
end
local function group(tab,key,side)
  if not tab then return nil end
  if side then return Try(tab.Create,tab,key,side) end
  return Try(tab.Create,tab,key)
end
local function sw(g,n,v) return g and Try(function() return g:Switch(n,v) end) end
local function sl(g,n,a,b,v) return g and Try(function() return g:Slider(n,a,b,v) end) end

buildMenu = function()

  local main=page("arcw основа")
  local items=page("arcw предметы")
  local combo=page("arcw комбо")
  local aid=page("arcw item saves")
  if not main or not items or not combo or not aid then return false end
  local side=Enum.GroupSide or {}
  local general=group(main,"arcw_general",side.Left)
  local vg=group(main,"Visuals",side.Left)
  local dg=group(main,"arcw_debug",side.Left)
  local push=group(main,"arcw_push_group",side.Right)
  local sg=group(main,"Save main hero",side.Right)
  local ally=group(main,"arcw_ally_group",side.Right)
  local mainItems=group(items,"arcw_main_group",side.Left)
  local cloneItems=group(items,"arcw_clone_group",side.Right)
  local reserve=group(items,"arcw_item_rules",side.Left)
  local healH=group(aid,"arcw_main_group",side.Left)
  local healD=group(aid,"arcw_clone_group",side.Right)
  local targeting=group(combo,"arcw_target_group",side.Left)
  local summon=group(combo,"arcw_summon_group",side.Left)
  local abilities=group(combo,"arcw_ability_group",side.Left)
  local magnetic=group(combo,"arcw_magnetic",side.Right)
  local speed=group(combo,"arcw_speed",side.Right)
  if not general or not vg or not dg or not sg or not mainItems or not cloneItems
    or not push or not ally or not reserve or not targeting or not summon or not abilities
    or not magnetic or not speed or not healH or not healD then return false end

  ui.enabled = sw(general, "Enabled", true)
  ui.key     = Try(function() return general:Bind("Combo key", Enum.ButtonCode.KEY_SPACE) end)
  ui.keyD    = Try(function() return general:Bind("Double combo key", Enum.ButtonCode.KEY_NONE) end)

  ui.linesOnly = sw(vg, "Only target lines", true)
  ui.targetVisual = sw(vg, "Highlight combo target", true)
  ui.targetLine = sw(vg, "Line to combo target", true)
  ui.saveLine=sw(vg,"arcw_save_line",true)
  ui.targetPredict = sw(vg, "Show predicted target position", false)
  ui.cloneStatus = sw(vg, "Double status above its health bar", true)

  ui.debug=sw(dg,"arcw_record",false)
  if ui.debug then Try(function() ui.debug:ToolTip("arcw_record_tip") end) end
  Journal.label=Try(function() return localization.Unwrap(dg):Label(tr("arcw_info")) end)

  ui.escape=sw(push,"arcw_escape",false)
  if ui.escape then Try(ui.escape.ToolTip,ui.escape,"arcw_escape_tip") end
  ui.escapeKey=Try(push.Bind,push,"arcw_force",Enum.ButtonCode.KEY_NONE)
  if ui.escapeKey then Try(ui.escapeKey.ToolTip,ui.escapeKey,"arcw_force_tip") end
  ui.escapeDir=Try(push.Combo,push,"arcw_direction",{"arcw_home","arcw_mouse","arcw_away"},0)
  ui.aField = sw(sg, "Auto-save main hero in Duel (Blade Mail: combo, then two fields)", true)
  ui.omniSave = sw(sg, "Omnislash: field edge or two fields with enemy support (1000)", false)
  local omniSettings=Plan.gear(ui.omniSave,"arcw_omni_gear",sg)
  ui.omniRadius=sl(omniSettings,"arcw_omni_radius",100,3000,1000)
  ui.reserveDuel = sw(sg, "Reserve combo fields if Duel is ready within 1500", true)
  ui.nightmareSave = sw(sg,"arcw_nightmare",false)
  ui.channelSave = sw(ally, "Interrupt Dismember on allies with a free body", true)
  ui.autoSphere = sw(sg, "Double: transfer Linken's Sphere to main hero on cooldown", true)
  if ui.autoSphere then Try(function() ui.autoSphere:ToolTip("arcw_transfers") end) end
  ui.sharpSave = sw(ally, "Double intercepts Sharpshooter for allies", true)
  ui.hookSave = sw(ally, "Double saves from Pudge's hook", true)

  ui.aidH=sw(healH,"arcw_aid_h",true)
  if ui.aidH then Try(ui.aidH.ToolTip,ui.aidH,"arcw_aid_tip") end
  Plan.menu(healH,Plan.aidH,"arcw_aid_items_h")
  ui.aidHpH=sl(healH,"arcw_aid_hp_h",1,99,30)
  ui.aidD=sw(healD,"arcw_aid_d",true)
  if ui.aidD then Try(ui.aidD.ToolTip,ui.aidD,"arcw_aid_tip") end
  Plan.menu(healD,Plan.aidD,"arcw_aid_items_d")
  ui.aidHpD=sl(healD,"arcw_aid_hp_d",1,99,30)
  if not Plan.aidH.widget then Try(healH.Label,healH,"arcw_lists_missing") end
  if not Plan.aidD.widget then Try(healD.Label,healD,"arcw_lists_missing") end

  ui.mainItems=sw(mainItems,"arcw_main",true)
  Plan.main.toggle=ui.mainItems and localization.Unwrap(ui.mainItems)
  Plan.menu(mainItems,Plan.main,"arcw_main_order")
  ui.blink = Plan.flag(Plan.main,"item_blink",mainItems,"Blink in")
  ui.mantaH = Plan.flag(Plan.main,"item_manta",mainItems,"Hero: Manta in combo")
  ui.cloneItems=sw(cloneItems,"arcw_clone",true)
  Plan.clone.toggle=ui.cloneItems and localization.Unwrap(ui.cloneItems)
  Plan.menu(cloneItems,Plan.clone,"arcw_clone_order")
  ui.blinkD = Plan.flag(Plan.clone,"item_blink",cloneItems,"Double: Blink in")
  ui.mantaD = Plan.flag(Plan.clone,"item_manta",cloneItems,"Double: Manta in combo")
  if not Plan.main.rank or not Plan.clone.rank then Try(function() reserve:Label("arcw_order_fail") end) end
  ui.smartCombo = sw(reserve, "Smart combo: reserve Hex or silence for threats (3000 / 6s)", false)
  local reserveSettings=Plan.gear(ui.smartCombo,"arcw_reserve",reserve)
  ui.threatRadius=sl(reserveSettings,"arcw_threat_radius",100,3000,3000)
  Plan.reserveMenu(reserveSettings)
  ui.pikeChase=sw(cloneItems,"arcw_pike_chase",false)
  if ui.pikeChase then Try(ui.pikeChase.ToolTip,ui.pikeChase,"arcw_pike_tip") end
  ui.linkenBlink=sw(cloneItems,"arcw_lbreak",false)
  if ui.linkenBlink then Try(ui.linkenBlink.ToolTip,ui.linkenBlink,"arcw_lbreak_tip") end
  ui.lotus   = sw(reserve, "No targeted casts into Lotus Orb", true)

  local nativeGroup = localization.Unwrap(targeting)
  ui.radius  = sl(targeting, "Target radius around cursor", 200, 1500, 600)
  ui.target = Try(function() return nativeGroup:Combo("Target", TARGET_EN, 0) end)
  if ui.target then localization.Register(ui.target,"Target") end
  ui.double  = sw(summon, "Tempest Double first", true)
  ui.tdAtTarget = sw(summon, "Tempest Double next to the target (not recommended)", false)
  ui.after   = sl(summon, "Double keeps fighting after combo key release (s)", 0, 8, 5)
  ui.chase   = sw(summon, "Double chases with Blink", true)
  ui.fluxChain=sw(abilities,"arcw_flux",true)
  if ui.fluxChain then Try(function() ui.fluxChain:ToolTip("arcw_flux_help") end) end
  ui.sparkH  = sw(abilities, "Hero: Spark Wraith in combo", true)
  ui.sparkD  = sw(abilities, "Double: Spark Wraith in combo", true)
  ui.units   = sw(summon, "Illusions and units join", true)

  ui.cField  = sw(magnetic, "Magnetic Field in combo (off: the combo casts none)", true)
  ui.closePair = sw(magnetic, "Overlapping fields on hero (enemy within 500)", false)
  local fields=Plan.gear(ui.closePair,"arcw_fields",magnetic)
  ui.closeRadius=sl(fields,"arcw_distance",0,1000,500)
  ui.pairMargin = sl(magnetic, "Distance to field edge (0 = auto)", 0, 50, 0)
  ui.lens    = sw(magnetic, "Hero stays in the fields' overlap (no walk out after the target)", true)

  ui.fast    = sw(speed, "Fast orders (no Umbrella delays)", true)
  ui.orderGap = sl(speed, "Gap between orders to one unit (ms)", OrderControl.minMs, 250, OrderControl.minMs)
  ui.direct  = sw(speed, "Direct orders (no selection switch)", true)
  ui.guard   = sw(speed, "Umbrella order-spam guard", true)

  for _,key in ipairs({"enabled","double","tdAtTarget","mainItems","cloneItems","smartCombo","chase","sparkH","sparkD","cField","closePair","lens","units","lotus","fast","direct","guard","aField","omniSave","reserveDuel","nightmareSave","channelSave","sharpSave","hookSave","linesOnly","targetVisual","targetLine","saveLine","targetPredict","cloneStatus"}) do
    local w=ui[key]
    if w and w.ToolTip then Try(w.ToolTip,w,"arcw_tip_"..key) end
  end
  local export=Try(function() return dg:Button("arcw_export",function() Journal.export("manual") end) end)
  if export then Try(function() export:ToolTip("arcw_export_tip") end) end
  local report=Try(function() return dg:Button("arcw_report",function() Journal.report() end) end)
  if report then Try(function() report:ToolTip("arcw_report_tip") end) end
  local debugGroup=localization.Unwrap(dg)
  Journal.labels={}
  for i=1,8 do
    local label=Try(debugGroup.Label,debugGroup,"arcw_lua #"..i)
    if label then
      Journal.labels[#Journal.labels+1]=label
      if label.Visible then Try(label.Visible,label,false) else Try(label.Name,label,"") end
    end
  end
  for key,w in pairs(ui) do ui[key] = localization.Unwrap(w) end
  return ui.key ~= nil
end
end

function OrderControl.readWidget(w) return w:Get() end
function OrderControl.down(w) return w:IsDown() end
on=function(w) return w ~= nil and Try(OrderControl.readWidget,w) == true end
configReport = function(reason)
  if not Journal.active then return end
  local values = {}
  for _, key in ipairs({ "enabled", "smartCombo", "fast", "direct", "guard", "target", "blink", "blinkD",
                         "tdAtTarget", "linkenBlink", "escape", "escapeDir", "fluxChain", "mainItems", "cloneItems", "mantaH", "mantaD",
                         "sparkH", "sparkD", "aidH", "aidD", "aidHpH", "aidHpD", "pikeChase",
                         "targetVisual", "targetLine", "saveLine", "targetPredict", "cloneStatus", "linesOnly",
                         "orderGap", "cField", "closePair", "closeRadius", "omniRadius", "threatRadius", "pairMargin", "aField", "omniSave", "reserveDuel", "nightmareSave", "autoSphere", "lens" }) do
    values[#values + 1] = key .. "=" .. Journal.value(ui[key] and Try(OrderControl.readWidget,ui[key]))
  end
  Note("arcw_lua reason=%s; %s", reason, table.concat(values, " "))
  Note("API PrepareUnitOrders=%s CastTarget=%s CastPosition=%s CastNoTarget=%s Guard=%s Budget=%s Queue=%s; guard result=%s",
    type(Player and Player.PrepareUnitOrders), type(Ability and Ability.CastTarget), type(Ability and Ability.CastPosition),
    type(Ability and Ability.CastNoTarget), type(Humanizer and Humanizer.IsSafeToCastOrder),
    type(Humanizer and Humanizer.OrdersCanBeCastedThisTick), type(Humanizer and Humanizer.GetOrderQueue),
    Journal.value(OrderControl.guardStatus()))
end
function Journal.message(key)
  if Journal.label then Try(Journal.label.Name,Journal.label,tr(key)) end
end
function Journal.export(reason)
  if not Journal.active then Journal.message("arcw_empty") return end
  local now=Try(GameRules.GetGameTime) or 0
  Journal.last=now
  configReport(reason)
  for _,p in ipairs({Plan.main,Plan.clone}) do
    Plan.read(p)
    Note("%s items: %s",p==Plan.main and "main" or "clone",p.order and table.concat(p.order,",") or "default")
  end
  local saved=Journal.save(reason)
  Journal.message(saved and "arcw_ok" or "arcw_fail")
end
local function num(w, d)
  local v = w and Try(OrderControl.readWidget,w)
  if type(v) == "number" then return v end
  return d
end

applyLanguage = function()
  local ru = localization.GetLanguage() == "ru"
  if ru == langRu then return end
  langRu = ru
  if ui.target then
    local options = {}
    for i,key in ipairs({ "Nearest to cursor (switches)", "Nearest to cursor, locked" }) do options[i]=tr(key) end
    local pick = num(ui.target,0)==1 and 1 or 0
    Try(function() ui.target:Update(options,pick) end)
  end

end

local G,U,D={},{},{}

function Journal.role(unit)
  if not unit then return "-" end
  if unit==Journal.main then return "main" end
  if unit==G.double then return "double" end
  if unit==G.target then return "target" end
  return "other"
end

function Journal.comboTime(now)
  return math.max(0,now-math.max(G.startAt or now,Journal.origin or now))
end

local Perf = {points={},indices={},teams={},epoch=0,mainBag={},doubleBag={}}

Perf.empty = {}
Perf.lists = {
  sides = { -1, 1 },
  offsets = { 0, 80, 160, 200, 240 },
  spells = { "arc_warden_flux", Spec.FIELD, "arc_warden_spark_wraith", "arc_warden_tempest_double" },
  windwalk = { "item_silver_edge", "item_invis_sword" },
  interrupt = { {"item_sheepstick",800,false}, {"item_abyssal_blade",150,true}, {"item_orchid",900,false}, {"item_bloodthorn",900,false} },
}
function Perf.clear(t)
  for k in pairs(t) do t[k]=nil end
end
function Perf.flush()
  Perf.clear(Perf.points)
  Perf.clear(Perf.indices)
  Perf.clear(Perf.teams)
  if Perf.phase then
    Perf.clear(Perf.phase)
    Perf.phase = nil
  end
  Perf.epoch=Perf.epoch+1
end
local function pos(u)
  if not u then return nil end
  if not G.frame then return Try(Entity.GetAbsOrigin,u) end
  local p=Perf.points[u]
  if not p then p=Try(Entity.GetAbsOrigin,u) Perf.points[u]=p end
  return p
end
local function idx(u)
  if not u then return 0 end
  if not G.frame then return Try(Entity.GetIndex,u) or 0 end
  local i=Perf.indices[u]
  if not i then
    i=Try(Entity.GetIndex,u)
    if i and i~=0 then Perf.indices[u]=i end
  end
  return i or 0
end
local function dist(a, b)
  local dx, dy = a.x - b.x, a.y - b.y
  return math.sqrt(dx * dx + dy * dy)
end
local function toward(from, to, step)
  local d = dist(from, to)
  if d < 1 then return from end
  return Vector(from.x + (to.x - from.x) / d * step, from.y + (to.y - from.y) / d * step, from.z)
end
local function alive(u) return u ~= nil and Try(Entity.IsAlive, u) == true end

local function apiAttackTarget(u)
  local read = NPC.GetAttackTarget or Entity.GetAttackTarget
  if read == nil then return nil end
  return Try(read, u)
end
local function visible(u) return Try(Entity.IsDormant, u) ~= true and Try(NPC.IsVisible, u) ~= false end
local function has(u, m) return Try(NPC.HasModifier, u, m) == true end
local function counterspell(u)
  return has(u, "modifier_antimage_counterspell") or has(u, "modifier_antimage_counterspell_ally")
end
local function hasState(u, s) return Try(NPC.HasState, u, s) == true end
local function MS() return Enum.ModifierState end
local function debuffImmune(u)
  return hasState(u, MS().MODIFIER_STATE_MAGIC_IMMUNE)
    or (MS().MODIFIER_STATE_DEBUFF_IMMUNE ~= nil and hasState(u, MS().MODIFIER_STATE_DEBUFF_IMMUNE))
    or has(u, "modifier_black_king_bar_immune")
end
local function teamOf(u)
  if not G.frame or not u then return Try(Entity.GetTeamNum,u) end
  local t=Perf.teams[u]
  if t==nil then t=Try(Entity.GetTeamNum,u) Perf.teams[u]=t end
  return t
end

local function stateLeft(u, list)
  local want = {}
  for i = 1, #list do want[list[i]] = true end

  local d = Try(NPC.GetStatesDuration, u, want, true) or Perf.empty
  local best = 0
  for _, v in pairs(d) do if type(v) == "number" and v > best then best = v end end
  return best
end

Spec.HOLD_MODS = { "modifier_sheepstick_debuff", "modifier_rod_of_atos_debuff", "modifier_gungnir_debuff", "modifier_bashed" }
local function holdModsLeft(u, now)
  local ours = nil
  for _, n in ipairs(Spec.HOLD_MODS) do
    local m = Try(NPC.GetModifier, u, n)
    local die = m and Try(Modifier.GetDieTime, m)
    if type(die) == "number" and die > now then ours = math.max(ours or 0, die - now) end
  end
  return ours
end
local function heldLeft(u)
  local left = stateLeft(u, { MS().MODIFIER_STATE_STUNNED, MS().MODIFIER_STATE_HEXED, MS().MODIFIER_STATE_ROOTED,
                              MS().MODIFIER_STATE_NIGHTMARED })
  local now = Try(GameRules.GetGameTime)
  if type(now) ~= "number" then return left end
  local ours = holdModsLeft(u, now)

  if ours and (left <= 0 or left > ours + 0.05) then return ours end
  return left
end
local function modLeft(u, name, now)
  local m = Try(NPC.GetModifier, u, name)
  local die = m and Try(Modifier.GetDieTime, m)
  if type(die) ~= "number" then return 0 end
  return math.max(0, die - now)
end

local function facingOff(u, p)
  local up, f = pos(u), Try(Entity.GetForwardPosition, u, 100)
  if up == nil or f == nil then return 9 end
  local a = atan2(f.y - up.y, f.x - up.x) - atan2(p.y - up.y, p.x - up.x)
  return math.abs((a + math.pi) % (2 * math.pi) - math.pi)
end

function Plan.waitControl(u,key)
  return G.waitBlink and u==G.waitBlink and (key=="item_bloodthorn" or key=="item_orchid" or key=="item_sheepstick")
end

Perf.activeSlots={0,1,2,3,4,5,16}
function Perf.collect(u,bag)
  local keys=bag.keys
  Perf.clear(keys)
  for _,slot in ipairs(Perf.activeSlots) do
    local it=NPC.GetItemByIndex(u,slot)
    if it then
      local n=Ability.GetName(it)
      if not n or n=="" then return false end
      keys[n]=true
      keys[Plan.key(n)]=true
    end
  end
  return true
end

function Perf.inventory(u,bag)
  if not G.frame or not NPC.GetItemByIndex then return end
  if bag.unit~=u or bag.scan~=Perf.epoch then
    if bag.unit~=u then bag.empty=nil end
    bag.scan,bag.unit=Perf.epoch,u
    bag.keys=bag.keys or {}
    bag.valid=Try(Perf.collect,u,bag)
    if bag.valid and not next(bag.keys) then
      bag.empty=bag.empty or {}
    else
      bag.empty=nil
    end
  end
  if bag.valid and not bag.empty then return bag.keys end
end

function Perf.lookup(u,bag,key)
  if G.frame and bag.unit==u and bag.scan==Perf.epoch and bag.valid then
    if bag.empty then
      if bag.empty[key] then return end
      local it=NPC.GetItem(u,key,true)
      if not it then bag.empty[key]=true end
      return it
    end
    if not bag.keys[key] then return end
  end
  return NPC.GetItem(u,key,true)
end

function Script.OnUnitInventoryUpdated(u)
  if not u then return end
  local bag
  if u==Perf.mainBag.unit or u==Perf.mainBag.actor then bag=Perf.mainBag
  elseif u==Perf.doubleBag.unit or u==Perf.doubleBag.actor then bag=Perf.doubleBag
  elseif u==Perf.enemyBag.unit then bag=Perf.enemyBag end
  if bag then bag.scan,bag.empty,bag.epoch=nil,nil,nil end
  if u==G.target and G.fights then
    local q=G.fights[idx(u)]
    if q then q.purgeAt=nil end
  end
end


local function item(u, name)
  if Plan.waitControl(u,name) then return nil end
  if Plan.noItems and Plan.noItems==u then return nil end
  if Plan.actor and not Plan.allows(Plan.forUnit(u),name) then return nil end
  if G.smartOwner and u==G.smartOwner and G.smartLocks[name] then return nil end
  if not G.frame or not u then
    if hasState(u,MS().MODIFIER_STATE_MUTED) then return nil end
    return Try(NPC.GetItem,u,name,true)
  end
  local bag=u==G.double and Perf.doubleBag or Perf.mainBag
  if bag.epoch~=Perf.epoch or bag.actor~=u then
    bag.actor,bag.epoch,bag.queries=u,Perf.epoch,0
    bag.seq=(bag.seq or 0)+1
    bag.allow=not hasState(u,MS().MODIFIER_STATE_MUTED)
    if not bag.stamp then bag.stamp,bag.slots={},{} end
  end
  if not bag.allow then return nil end
  if bag.stamp[name]==bag.seq then return bag.slots[name] end
  bag.queries=bag.queries+1
  if bag.queries==7 then Perf.inventory(u,bag) end
  local it=Try(Perf.lookup,u,bag,name)
  bag.slots[name],bag.stamp[name]=it,bag.seq
  return it
end
local function castable(u, ab) return ab ~= nil and ab ~= false and Try(Ability.IsCastable, ab, Try(NPC.GetMana, u) or 0) == true end
local function attackRange(u)
  return (Try(NPC.GetAttackRange,u) or 625)+(Try(NPC.GetAttackRangeBonus,u) or 0)
end
local function castBonus(u) return Try(NPC.GetCastRangeBonus, u) or 0 end

local function hulls(u, h) return (Try(NPC.GetHullRadius, u) or 24) + (Try(NPC.GetHullRadius, h) or 24) end

function Perf.list(api, key)
  local f = G.frame
  if f and f[key] then return f[key] end
  local list = api and Try(api.GetAll)
  if type(list) ~= "table" then return {} end
  if f then f[key] = list end
  return list
end
function Perf.members()
  if not G.frame or not Heroes.Count then return Perf.list(Heroes,"heroes") end
  if G.frame.members then return G.frame.members end
  local count=Try(Heroes.Count)
  local r=G.roster
  local list=G.frame.heroes
  if not list and r and count==r.count and G.lastNow>=r.at and G.lastNow-r.at<0.25 then
    list=r.list
  else
    list=list or Perf.list(Heroes,"heroes")
    if count and count==#list then
      r=r or {set={}}
      Perf.clear(r.set)
      for _,u in ipairs(list) do r.set[u]=true end
      r.count,r.list,r.at=count,list,G.lastNow
      G.roster=r
    else G.roster=nil end
  end
  G.frame.members=list
  return list
end

function Script.OnNpcSpawned(u)
  if G.nightmareImages then G.nightmareImages=nil end
  if G.roster and Try(NPC.IsHero,u)~=false then
    G.roster=nil
    if G.frame then G.frame.heroes,G.frame.members=nil,nil end
  end
end

function Script.OnEntityDestroy(u)
  if G.nightmare and G.nightmare.actor==u then G.nightmare=nil end
  if G.roster and G.roster.set[u] then
    G.roster=nil
    if G.frame then G.frame.heroes,G.frame.members=nil,nil end
  end
end


function Perf.avg(flow)
  if not NetChannel or flow == nil then return nil end
  local f = G.frame
  if f and f[flow] ~= nil then return f[flow] end
  local v = Try(NetChannel.GetAvgLatency,flow)
  if f and type(v) == "number" then f[flow] = v end
  return v
end

function Perf.auxOpen(now)
  return G.auxOlder == nil or now < G.auxLatest or now >= G.auxOlder + 0.060
end
function Perf.aux(now,fn,...)
  if not Perf.auxOpen(now) or not fn(...) then return false end
  if G.auxLatest and now < G.auxLatest then G.auxLatest = nil end
  G.auxOlder, G.auxLatest = G.auxLatest, now
  if G.stats then G.stats.aux = G.stats.aux+1 end
  return true
end

function Perf.prune(now)
  G.nextPrune = now + 3
  for id, at in pairs(G.atkAt) do
    if now - at > 2 then G.atkAt[id] = nil end
  end
  for id, untilT in pairs(G.imageManual) do
    if now >= untilT then G.imageManual[id] = nil end
  end
  for id, stamp in pairs(G.unitOrderAt or Perf.empty) do
    if now - stamp.at > 3 and not U[id] and not (G.duelWalk and G.duelWalk.stamp == stamp) then
      G.unitOrderAt[id] = nil
    end
  end
  for id, a in pairs(G.unitAttack) do
    if now - a.at > 3 and not alive(a.actor) then G.unitAttack[id] = nil end
  end

end
function Perf.begin(now, debugOn)

  if Perf.reading then Perf.flush() end
  Perf.reading=true
  G.frame = G.frameCache or {}
  if not debugOn then G.stats = nil return end
  local s = G.stats
  if not s or now < s.start then
    s = {start=now,nextSample=now,total=0,aux=0,peak=0,timeouts=0}
    G.stats = s
  end
  s.current = 0
  if now < s.nextSample then return end
  s.nextSample = now + 0.2
  if not Enum.Flow or not NetChannel then return end
  local out = Enum.Flow.FLOW_OUTGOING and Try(NetChannel.GetLatency,Enum.Flow.FLOW_OUTGOING)
  local incoming = Enum.Flow.FLOW_INCOMING and Try(NetChannel.GetLatency,Enum.Flow.FLOW_INCOMING)
  if type(out) == "number" and out >= 0 then s.maxOut = math.max(s.maxOut or 0,out*1000) end
  if type(incoming) == "number" and incoming >= 0 then s.maxIn = math.max(s.maxIn or 0,incoming*1000) end
end
function Perf.finish(now)
  G.smartOwner,G.waitBlink=nil,nil
  if not G.nextPrune or now >= G.nextPrune then Perf.prune(now) end
  Perf.flush()
  Perf.reading=false
  if G.frame then
    for k in pairs(G.frame) do G.frame[k] = nil end
    G.frameCache, G.frame = G.frame, nil
  end
  local s = G.stats
  if not s then return end
  s.peak = math.max(s.peak,s.current)
  s.updates = (s.updates or 0)+1
  if G.soloIdle then
    s.solo, s.soloOrders = (s.solo or 0)+1, (s.soloOrders or 0)+s.current
  end
  if now-s.start >= 5 then
    Note("perf %.1fs orders=%d aux=%d peak/update=%d castTimeouts=%d maxOutMs=%s maxInMs=%s soloUpdates=%d/%d soloOrders=%d",
      now-s.start,s.total,s.aux,s.peak,s.timeouts,s.maxOut and string.format("%.1f",s.maxOut) or "n/a",
      s.maxIn and string.format("%.1f",s.maxIn) or "n/a",
      s.solo or 0,s.updates or 0,s.soloOrders or 0)
    G.stats = nil
  end
end

local function reset()
  Perf.flush()
  Perf.reading = false
  Perf.mainBag, Perf.doubleBag, Perf.enemyBag = {}, {}, {}
  Perf.selected, Perf.joinSeen, Perf.joinUnits = nil, nil, nil
  if Perf.resetDefense then Perf.resetDefense() end

  ECHO.n = 0
  for i = 1, 8 do ECHO[i] = nil end
  G = {
    target = nil, wasHeld = false, startAt = 0, afterUntil = -100, releasedAt = -100,
    cand = nil, candSince = 0,
    fights = {}, lastFieldAt = -100,
    fields = {},
    pair = nil,
    track = {},
    double = nil, doubleAt = -100,
    imageManual = {}, closeBuffer = {},
    atkAt = {},
    midasAt = {},
    unitAttack = {}, unitsAt = -100,
    held = false, heroFocused = false, heroLoss = 0, heroAttackers = 0, lastNow = 0,
  }
  U = {}
  D = {
    playerAt = -100,
    hookLease = -100,
    bornAt = nil, lasts = 18, life = nil, had = false,
  }

end
reset()

local function unitState(u)
  local i = idx(u)
  local s = U[i]
  if s == nil then
    s = {
      pending = nil,
      inflight = {},
      backoff = {},
      refused = {},
      nextOrder = 0, extraMs = 0, cleanCasts = 0,
      castAt = {},
      lastFluxAt = -100, lastSparkAt = -100,
      attackSentAt = nil, lastCastAt = -100, lastAttackAt = -100,
      attackTarget = nil, attackCastAt = -100, attackProgressAt = -100,
      hp = {},
    }
    U[i] = s
  end
  return s
end

local function hpLoss2s(u, s, now)
  local hp, maxHp = Try(Entity.GetHealth, u) or 0, Try(Entity.GetMaxHealth, u) or 1
  local h = s.hp

  local first, last = h.first or 1, h.last or 0
  local reuse
  if last >= first and now < h[last].t then
    h, first, last = {}, 1, 0
    s.hp = h
  end
  while first <= last and now - h[first].t > 2.0 do
    reuse, h[first], first = h[first], nil, first+1
  end
  while first <= last and h[last].hp <= hp do
    reuse, h[last], last = h[last], nil, last-1
  end
  if first > last then first, last = 1, 0 end
  local sample = reuse or {}
  sample.t, sample.hp = now, hp
  h[last+1], h.first, h.last = sample, first, last+1
  return (h[first].hp - hp) / math.max(1, maxHp)
end

local function castingAt(e)
  if not NPC.GetAbilityByIndex or not Ability.IsInAbilityPhase then return false end
  local phases
  if G.frame and G.heroIn and G.double then
    phases = G.phaseCache or {}
    G.phaseCache, Perf.phase = phases, phases
    if phases[e] ~= nil then return phases[e] end
  end
  local complete = true
  for i = 0, 9 do
    local ok, ab = pcall(NPC.GetAbilityByIndex, e, i)
    if not ok then
      complete = false
    elseif ab then
      local active = Try(Ability.IsInAbilityPhase, ab)
      if active == true then
        if phases then phases[e] = true end
        return true
      end
      if active == nil then complete = false end
    end
  end
  if phases and complete then phases[e] = false end
  return false
end

local Duel = {
  hero="npc_dota_hero_legion_commander", spell="legion_commander_duel",
  mod="modifier_legion_commander_duel", reflect="modifier_item_blade_mail_reflect"
}
function Duel.enemy(me,e)
  return alive(e) and Try(NPC.GetUnitName,e)==Duel.hero and teamOf(e)~=teamOf(me)
    and Try(NPC.IsIllusion,e)~=true
end
function Duel.readyNear(me,e)
  if not Duel.enemy(me,e) or not visible(e) or hasState(e,MS().MODIFIER_STATE_OUT_OF_GAME) then return false end
  local ab=Try(NPC.GetAbility,e,Duel.spell)
  if not ab or (Try(Ability.GetLevel,ab) or 0)<1 then return false end
  local cd=Try(Ability.GetCooldown,ab)
  return type(cd)=="number" and cd<=0
end

local function fieldTrigger()
  return math.max(0,math.min(1000,num(ui.closeRadius,500)))
end

local function danger(u, now, closeEnemies, reserve)
  local trigger=closeEnemies and fieldTrigger() or 0
  local key = u == G.double and "doubleDanger" or "heroDanger"
  local z = G[key]
  if not z then z = { spots = {} } G[key] = z end
  z.focused, z.incoming, z.near, z.attackers, z.reserve = false, false, 0, 0, nil
  if #z.spots > 0 then Perf.clear(z.spots) end
  local up = pos(u)
  if up == nil then return z end
  for _, e in ipairs(Try(Heroes.InRadius, up, reserve and 1500 or 1400, teamOf(u), Enum.TeamType.TEAM_ENEMY, false, true) or Perf.empty) do
    local ep = pos(e)
    if ep and alive(e) then
      local i = idx(e)
      if Try(NPC.IsAttacking, e) == true then G.atkAt[i] = now end
      local dd, off = dist(up, ep), facingOff(e, up)
      if reserve and dd<=1500 and Duel.readyNear(u,e) then z.reserve=true end
      local swung = now - (G.atkAt[i] or -100)
      if (dd < 900 or dd<=trigger) and Try(NPC.IsIllusion, e) ~= true then
        if dd < 900 then z.near = z.near + 1 end
        if closeEnemies and dd <= trigger and visible(e) and teamOf(e) ~= teamOf(u)
          and not hasState(e,MS().MODIFIER_STATE_OUT_OF_GAME) then
          closeEnemies[#closeEnemies+1] = {unit=e,p=ep}
        end
      end
      local reach = off < 0.45 and swung < 1.2 and attackRange(e)
      if reach and dd < reach + 200 then z.focused = true end
      if reach and off < 0.35 and swung < 0.45 and dd <= reach + 200 then
        z.attackers = z.attackers + 1
        z.spots[#z.spots + 1] = { p = ep, r = reach, mkb = Try(NPC.GetItem, e, "item_monkey_king_bar", true) ~= nil }
      end
      if not z.incoming and off < 0.25 and dd < 1100 and castingAt(e) then z.incoming = true end
    end
  end
  return z
end

local function velocity(h, now)
  local p = pos(h)
  local id = idx(h)
  if p == nil or not alive(h) then G.track[id] = nil return 0, 0 end
  local count, oldest, oldestAt = 0, nil, math.huge
  for key, sample in pairs(G.track) do
    if now < sample.t or now - sample.t > 2 or not alive(sample.unit) then G.track[key] = nil
    else
      count = count + 1
      if key ~= id and sample.t < oldestAt then oldest, oldestAt = key, sample.t end
    end
  end
  local s = G.track[id]
  if s == nil or s.unit ~= h or now - s.t > 0.5 then
    if s == nil and count >= 16 and oldest then G.track[oldest] = nil end
    G.track[id] = { unit = h, x = p.x, y = p.y, t = now, vx = 0, vy = 0 }
    return 0, 0
  end
  local dt = now - s.t
  if dt > 0.02 then
    local vx, vy = (p.x - s.x) / dt, (p.y - s.y) / dt
    if vx * vx + vy * vy > 900 * 900 then
      s.vx, s.vy, s.movingAt = 0, 0, nil
    else
      if vx*vx+vy*vy>1600 then s.movingAt,s.moveX,s.moveY=now,vx,vy end
      s.vx = s.vx * 0.65 + vx * 0.35
      s.vy = s.vy * 0.65 + vy * 0.35
    end
    s.x, s.y, s.t = p.x, p.y, now
  end
  return s.vx, s.vy
end
local function predict(h, now, ahead)
  local p = pos(h)
  local vx, vy = velocity(h, now)
  return Vector(p.x + vx * ahead, p.y + vy * ahead, p.z)
end

local function nearestHero(me, center, r)
  local best, bestD = nil, r
  for _, h in ipairs(Try(Heroes.InRadius, center, r, teamOf(me), Enum.TeamType.TEAM_ENEMY, true, true) or Perf.empty) do
    local p = pos(h)
    if p and alive(h) and visible(h) and Try(NPC.IsIllusion, h) ~= true then
      local d = dist(p, center)
      if d < bestD then best, bestD = h, d end
    end
  end
  return best
end

local function genuine(h)
  if h == nil or Try(NPC.IsIllusion, h) ~= true then return h end
  local name, team, best = Try(NPC.GetUnitName, h), teamOf(h), nil
  for _, u in ipairs(Perf.list(Heroes,"heroes")) do
    if alive(u) and Try(NPC.IsIllusion, u) ~= true and Try(NPC.GetUnitName, u) == name and teamOf(u) == team then
      if visible(u) then return u end
      best = best or u
    end
  end
  return best
end

local function cursorHero(me)
  local cursor = Try(Input.GetWorldCursorPos)
  if cursor == nil then return nil end
  local best, bestD = nil, num(ui.radius, 600)
  for _, h in ipairs(Try(Heroes.InRadius, cursor, bestD, teamOf(me), Enum.TeamType.TEAM_ENEMY, false, true) or Perf.empty) do
    local p = pos(h)
    if p and alive(h) and visible(h) then
      local d = dist(p, cursor)
      if d < bestD then best, bestD = h, d end
    end
  end
  return genuine(best)
end

local function targetMode() return num(ui.target,0)==1 and 1 or 0 end

local function pickTarget(me)
  local mp=pos(me)
  local h = cursorHero(me)
  if h == nil then h = mp and nearestHero(me, mp, 850) end
  return h or nil
end

local function findDouble(me, now)
  if not G.summon and G.double and alive(G.double) and now - G.doubleAt < 0.25 then return G.double end
  local td = Try(NPC.GetAbility, me, "arc_warden_tempest_double")
  local cd = td and CustomEntities and Try(CustomEntities.GetTempestDouble,td)
  if cd and alive(cd) then
    G.double, G.doubleAt = cd, now
    return cd
  end
  if G.summon and G.double and alive(G.double) then return G.double end
  if not G.summon and now - G.doubleAt < 0.25 then return nil end
  G.doubleAt, G.double = now, nil
  local player = Try(Players.GetLocal)
  local pid = player and Try(Player.GetPlayerID, player)
  local mainIndex = idx(me)
  for _, u in ipairs(Perf.list(Heroes,"heroes")) do
    if idx(u) ~= mainIndex and alive(u) and Try(NPC.GetUnitName, u) == Spec.ARC and has(u, Spec.DOUBLE_MOD)
      and (pid == nil or Try(NPC.IsControllableByPlayer, u, pid) ~= false) then
      G.double = u
      break
    end
  end
  return G.double
end

local ORDER = { move = 1, attack = 4, castPos = 5, castTarget = 6, castNo = 8, hold = 10 }

function OrderControl.guardStatus()
  local check = Humanizer and Humanizer.IsSafeToCastOrder
  if type(check)=="function" then return Try(check) end
  return nil
end

function OrderControl.guardOk(now)
  if not on(ui.guard) then return true end
  local result = OrderControl.guardStatus()
  local ok = result == true
  if type(result) ~= "boolean" and not G.guardUnavailable then
    Note("order guard unavailable; automated orders wait (disable the visible guard only if intended)")
    G.guardUnavailable = true
  elseif type(result) == "boolean" then G.guardUnavailable = nil end
  if not ok and G.guardSince == nil then G.guardSince = now
  elseif ok and G.guardSince ~= nil then
    if now - G.guardSince >= 0.02 then Note("umbrella guard held orders %.2f s  t=%.2f", now - G.guardSince, Journal.comboTime(now)) end
    G.guardSince = nil
  end
  return ok
end

function OrderControl.budgetLeft(now)
  if not on(ui.guard) then return true end
  if G.orderTick ~= now then
    local readBudget = Humanizer and Humanizer.OrdersCanBeCastedThisTick
    local budget = type(readBudget)=="function" and Try(readBudget) or nil
    G.orderTick, G.orderUsed = now, 0
    G.orderBudget = type(budget) == "number" and math.max(0, math.floor(budget)) or 1
    if G.orderBudget == 0 and now - (G.budgetNoteAt or -100) >= 2 then
      G.budgetNoteAt = now
      Note("umbrella order budget is 0 this tick: orders wait (the guard switch controls this)  t=%.2f", Journal.comboTime(now))
    end
  end
  return G.orderUsed < G.orderBudget
end
function OrderControl.orderGap(s)
  local base = math.max(OrderControl.minMs, num(ui.orderGap, OrderControl.minMs))
  local extra = s and s.extraMs or 0
  if extra > 0 then base = math.max(base, OrderControl.stableMs) end
  return math.min(120, base + extra) / 1000
end

function OrderControl.feedback(s, p, now, success)
  if not success then
    s.cleanCasts, s.failedAt = 0, now
    if (p.stamp and p.stamp.accelerated) or
       (p.freeAt and not p.requireReply and not p.phaseSeen and not p.queueSeen) then
      s.extraMs = math.min(60, s.extraMs + 17)
    end
  elseif s.extraMs > 0 and p.sentAt > (s.failedAt or -math.huge) then
    s.cleanCasts = s.cleanCasts + 1
    if s.cleanCasts >= 8 then
      s.extraMs, s.cleanCasts = math.max(0, s.extraMs - 17), 0
    end
  else
    return
  end
  if on(ui.debug) then Note("timing: unit=%s extra=%d ms clean=%d", Journal.role(p.actor), s.extraMs, s.cleanCasts) end
end

function OrderControl.waiting(p, now)
  return p.requireReply or p.phaseSeen or p.queueSeen or p.freeAt == nil or now < p.freeAt
end

function OrderControl.fastReady(s, last, now)
  if not s or #s.inflight ~= 0 or s.extraMs ~= 0 or now < s.nextOrder then return false end
  if not last.confirmed or not last.verified or now < last.finishAt then return false end
  if Try(NPC.IsChannellingAbility,last.actor) ~= false or has(last.actor,"modifier_teleporting") then return false end
  local queue = Try(Humanizer and Humanizer.GetOrderQueue)
  if type(queue) ~= "table" then return false end
  for _,row in pairs(queue) do
    if type(row) ~= "table" or not row.unit or row.unit == last.actor or idx(row.unit) == idx(last.actor) then
      return false
    end
  end
  return true
end

function OrderControl.canSend(key, now)
  local s = U[key]
  if s then
    for _, p in ipairs(s.inflight) do
      if OrderControl.waiting(p, now) then return false end
    end
  end
  local last = G.unitOrderAt and G.unitOrderAt[key]
  if not last or now < last.at then return true end
  local gap = OrderControl.orderGap(s)
  if not last.confirmed and not last.move then gap = math.max(gap, OrderControl.speculative) end
  if now < last.at + gap then return false end
  if now < last.at + OrderControl.stableMs / 1000 then
    if not OrderControl.fastReady(s,last,now) then return false end
    return true, true
  end
  return true
end

function OrderControl.submit(unit, after, fn, ...)
  if type(fn) ~= "function" then return false end
  local now = Try(GameRules.GetGameTime) or 0
  if not OrderControl.guardOk(now) or not OrderControl.budgetLeft(now) then return false end
  local key = idx(unit)
  if key == 0 then return false end
  local accelerated
  if after then

    local s = U[key]
    if not s or s.pending ~= after or #s.inflight ~= 1 or s.inflight[1] ~= after
      or not after.breakLinken or after.actor ~= unit or after.confirmed
      or not after.stamp or after.stamp.at ~= now or G.unitOrderAt[key] ~= after.stamp
      or (after.key ~= "item_bloodthorn" and after.key ~= "item_orchid") then return false end
    local hex
    if fn == Player.PrepareUnitOrders then
      local _,kind,target,_,ab,_,actor,queued = ...
      if kind ~= ORDER.castTarget or actor ~= unit or target ~= after.target or queued ~= true then return false end
      hex = ab
    elseif fn == Ability.CastTarget then
      local ab,target,queued = ...
      if target ~= after.target or queued ~= true then return false end
      hex = ab
    else return false end
    if Try(Ability.GetName,hex) ~= "item_sheepstick" then return false end
  else
    local allowed
    allowed, accelerated = OrderControl.canSend(key,now)
    if not allowed then return false end
  end
  local ok, result = pcall(fn, ...)

  if G.frame then Perf.flush() end
  if ok and result ~= false then
    if G.stats then
      G.stats.total, G.stats.current = G.stats.total+1, G.stats.current+1
    end
    local move = fn == NPC.MoveTo or (fn == Player.PrepareUnitOrders and select(2, ...) == ORDER.move)
    G.unitOrderAt = G.unitOrderAt or {}
    local previous = G.unitOrderAt[key]
    G.unitOrderAt[key] = { at = now, move = move, accelerated = accelerated }
    if accelerated and on(ui.debug) then
      Note("timing: confirmed fast order unit=%s gap=%.2f ms",Journal.role(unit),(now-previous.at)*1000)
    end
    if on(ui.guard) then G.orderUsed = G.orderUsed + 1 end
    return true
  end
  if not ok and now - (G.dispatchErrorAt or -100) >= 2 then
    G.dispatchErrorAt = now
    Note("API error sending order")
  end
  return false
end

function OrderControl.orderCall(unit,fn,...) return OrderControl.submit(unit,nil,fn,...) end

local function direct(u, kind, target, p, ab, after)
  if not on(ui.direct) or type(Player) ~= "table" or type(Player.PrepareUnitOrders) ~= "function" then return false end
  local player = Try(Players.GetLocal)
  if player == nil then return false end
  local I = Enum.PlayerOrderIssuer
  local issuer = (I and I.DOTA_ORDER_ISSUER_PASSED_UNIT_ONLY) or 3
  return OrderControl.submit(u,after,Player.PrepareUnitOrders,player,kind,target,p or Vector(0,0,0),ab,issuer,u,
                     after ~= nil,false,false,after == nil and on(ui.fast),"arcw_lua")
end

function OrderControl.attackOrder(player, u, h)
  return direct(u, ORDER.attack, h, pos(h), nil)
    or OrderControl.orderCall(u, Player.AttackTarget, player, u, h, false, false, on(ui.fast), "arcw_lua")
end

function OrderControl.dispatchCast(u, ab, h, where, aimed, point, after)

  if aimed and h ~= nil and teamOf(h) ~= teamOf(u) and counterspell(h) then return false end
  if after then
    if not aimed or h ~= after.target then return false end
    if on(ui.direct) and type(Player)=="table" and type(Player.PrepareUnitOrders)=="function" then
      return direct(u,ORDER.castTarget,h,nil,ab,after)
    end
    return OrderControl.submit(u,after,Ability.CastTarget,ab,h,true,false,false,"arcw_lua")
  end
  if aimed then
    return direct(u, ORDER.castTarget, h, nil, ab)
      or OrderControl.orderCall(u, Ability.CastTarget, ab, h, false, false, on(ui.fast), "arcw_lua")
  elseif point then
    return direct(u, ORDER.castPos, nil, where, ab)
      or OrderControl.orderCall(u, Ability.CastPosition, ab, where, false, false, on(ui.fast), "arcw_lua")
  end
  return direct(u, ORDER.castNo, nil, nil, ab)
    or OrderControl.orderCall(u, Ability.CastNoTarget, ab, false, false, on(ui.fast), "arcw_lua")
end

function OrderControl.castMode(ab, h)
  local B = Enum.AbilityBehavior
  local b = toInteger(Try(Ability.GetBehavior, ab) or 0) or 0
  local aimed = h ~= nil and (b & B.DOTA_ABILITY_BEHAVIOR_UNIT_TARGET) ~= 0
  local point = not aimed and (b & B.DOTA_ABILITY_BEHAVIOR_POINT) ~= 0
  return aimed, point, (b & Spec.IMMEDIATE) ~= 0
end

local function send(u, s, ab, label, h, p, now, after)
  local key = Try(Ability.GetName, ab) or label
  local cd0, ch0 = Try(Ability.GetCooldown, ab) or 0, Try(Item.GetCurrentCharges, ab)
  local ach0 = Try(Ability.GetCurrentCharges, ab)
  local aimed, point, immediate = OrderControl.castMode(ab, h)
  local where = point and (p or pos(h or u)) or nil

  local zone=G.closeZone
  if zone and zone.locked and u==zone.main and (point or (aimed and h~=u)) then
    local up,goal=pos(u),where or (h and pos(h))
    local range=Try(Ability.GetCastRange,ab) or 0
    if range>0 and up and goal and dist(up,goal)>range+castBonus(u) then return false end
  end
  if not OrderControl.dispatchCast(u, ab, h, where, aimed, point, after) then return false end

  local up, at = pos(u), (h and pos(h)) or p
  local walk, turn, reach = 0, 0, true
  if up and at then
    local range = (Try(Ability.GetCastRange, ab) or 0) + castBonus(u)
    if range > 0 then
      walk = math.max(0, dist(up, at) - range) / math.max(100, Try(NPC.GetMoveSpeed, u) or 300)
      reach = dist(up, at) <= range - ((aimed and h ~= u) and 80 or 0)
    end
    turn = Try(NPC.GetTimeToFacePosition, u, at) or 0
  end
  local cp = math.max(0, Try(Ability.GetCastPoint, ab) or 0)
  s.pending = { ab = ab, actor = u, target = h, where = where, stamp = G.unitOrderAt[idx(u)],
                orderType = aimed and ORDER.castTarget or point and ORDER.castPos or ORDER.castNo,
                key = key, sentAt = now, cp = cp + walk + turn, cd0 = cd0,
                ch0 = ch0, ach0 = ach0,
                aimed = aimed, echo = not has(u, Spec.DOUBLE_MOD), turn = turn }
  if after then
    s.pending.cp = s.pending.cp + after.cp
    s.pending.queuedAfter = after
  end

  local moves = key:find("blink", 1, true) ~= nil or key == "item_harpoon" or key == "item_manta"
    or key == "item_tpscroll" or key:find("travel_boots", 1, true) ~= nil

  local sure = key == "item_sheepstick" or key == "item_rod_of_atos" or key == "item_gungir"
    or key == "item_nullifier" or key == "item_abyssal_blade" or key == "item_bloodthorn" or key == "item_orchid"
  s.pending.requireReply = s.extraMs > 0 or s.pending.stamp.accelerated == true
  if immediate and not moves and not sure then
    s.pending.freeAt = now
  elseif reach and walk == 0 and not moves and not sure then
    s.pending.freeAt = now + (turn > 0.02 and turn + 0.03 or 0) + cp + math.max(OrderControl.speculative, OrderControl.orderGap(s))
  end
  s.inflight[#s.inflight + 1] = s.pending
  s.nextOrder = now
  s.lastCastAt = now
  s.castAt[key] = now
  if on(ui.debug) then
    local free = not s.pending.requireReply and s.pending.freeAt
    local action=Journal.action(key)
    if after then action=action.." (queued after "..Journal.action(after.key)..")" end
    Note("%s -> %s  t=%.2f%s", has(u, Spec.DOUBLE_MOD) and "double" or "hero", action, Journal.comboTime(now),
         free and string.format("  next +%.2f", free - now) or "  waits for the game")
  end
  return true
end

function OrderControl.forgetField(p)
  local f = p.field
  if f == nil then return end
  for i = #G.fields, 1, -1 do
    if G.fields[i] == f then table.remove(G.fields, i) end
  end
  if G.lastFieldAt == p.sentAt then G.lastFieldAt = -100 end
  if p.pair and G.closeZone==p.pair then G.closeZone=nil end
  if p.half and G.pair == p.pair then
    if p.half == "hero" then G.pair.heroDone = false else G.pair.doubleDone = false end
  end
end

function OrderControl.castReplyWindow(p, now)
  local delay = Spec.LATENCY
  if type(NetChannel) == "table" and Enum.Flow then
    local outgoing = Perf.avg(Enum.Flow.FLOW_OUTGOING)
    local incoming = Perf.avg(Enum.Flow.FLOW_INCOMING)
    if type(outgoing) == "number" and outgoing >= 0 then delay = math.max(delay, outgoing + (type(incoming) == "number" and math.max(0, incoming) or outgoing)) end
  end
  for i = 1, 8 do
    local sample = ECHO[i]
    if sample and now >= sample.at and now - sample.at < 10 then delay = math.max(delay, sample.v) end
  end
  local queue = Try(Humanizer and Humanizer.GetOrderQueue)
  if type(queue) == "table" and p.actor then
    local waiting = false
    for _, q in ipairs(queue) do
      local targetFits = not p.aimed or q.targetIndex == idx(p.target)
      local pointFits = p.where == nil or (q.position and type(q.position.x) == "number"
        and type(q.position.y) == "number" and dist(q.position, p.where) <= 16)
      if q.unit == p.actor and q.abilityIndex == idx(p.ab) and q.orderType == p.orderType and targetFits and pointFits then
        waiting = true break
      end
    end
    if waiting then
      p.queueSeen = true

      if now - p.sentAt <= math.max(3, delay * 4) + p.cp then return nil end
      p.queueExpired = true
    end
    if p.queueSeen and not waiting and p.queueGoneAt == nil then p.queueGoneAt = now end
  end
  return (p.queueGoneAt or p.sentAt) + delay + p.cp + 0.35
end
function OrderControl.mantaDuration(m)
  local phase=Try(Ability.GetLevelSpecialValueFor,m,"invuln_duration")
  if type(phase)=="number" and phase>0 and phase<1 then return phase end
  return 0.1
end

local function open(s, p, now)
  local function confirmed()
    if not p.confirmed then
      p.confirmed, p.confirmedAt = true, now
      if Journal.active then Note("confirmed actor=%s key=%s",Journal.role(p.actor),Journal.action(p.key)) end
      if p.stamp then
        p.stamp.confirmed = true
        p.stamp.verified = p.phaseClear and not p.queueSeen and p.key ~= "item_tpscroll"
          and p.key ~= "item_travel_boots" and p.key ~= "item_travel_boots_2"
        p.stamp.actor, p.stamp.finishAt = p.actor, p.sentAt + p.cp
      end
      OrderControl.feedback(s, p, now, true)
      if p.key=="item_manta" then
        s.mantaUntil=now+OrderControl.mantaDuration(p.ab)
      end
      if p.field then
        p.field.confirmed = true
        if p.pair and p.pair.close and on(ui.debug) then
          Note("close fields: %s W confirmed t=%.2f",p.half,Journal.comboTime(now))
        end
        p.field.at = math.max(p.field.at, p.sentAt + p.cp)
      end
      if p.onConfirm then p.onConfirm(now) end
    end
    s.refused[p.key] = 0
    return false
  end
  local phase = Try(Ability.IsInAbilityPhase, p.ab)
  p.inPhase, p.phaseClear = phase == true, phase == false
  if p.inPhase then
    if p.echo and not p.phaseSeen and now - p.sentAt <= 1 then

      ECHO.n = ECHO.n + 1
      ECHO[(ECHO.n - 1) % 8 + 1] = { v = math.max(0, now - p.sentAt - (p.turn or 0)), at = now }
    end
    p.phaseSeen, p.gone = true, 0
    return true
  end
  local cd = Try(Ability.GetCooldown, p.ab) or 0

  local ch = p.ch0 and Try(Item.GetCurrentCharges, p.ab)
  local ach = p.ach0 and Try(Ability.GetCurrentCharges, p.ab)
  if type(ach) == "number" and type(p.ach0) == "number" and ach < p.ach0 then return confirmed() end
  if type(ch) == "number" and type(p.ch0) == "number" and ch < p.ch0 then
    return confirmed()
  end
  if cd > p.cd0 + 0.01 or (cd > 0 and p.cd0 <= 0) then
    return confirmed()
  end
  if p.phaseSeen and p.goneAt ~= now then p.gone, p.goneAt = (p.gone or 0) + 1, now end
  local deadline = OrderControl.castReplyWindow(p, now)
  if deadline and p.queuedAfter then
    local lead = p.queuedAfter

    if not lead.confirmed then
      for _,old in ipairs(s.inflight) do if old==lead then return true end end
    else
      deadline = math.max(deadline,lead.confirmedAt+0.35)
    end
  end

  if deadline ~= nil and now > deadline then
    if G.stats then G.stats.timeouts = G.stats.timeouts+1 end
    OrderControl.feedback(s, p, now, false)
    if p.phaseSeen then
      s.backoff[p.key] = now + 0.15
      Note("cut %s  t=%.2f", Journal.action(p.key), Journal.comboTime(now))
    else
      local n = (s.refused[p.key] or 0) + 1
      s.refused[p.key] = n

      s.backoff[p.key] = now + (p.key == "item_hand_of_midas" and 8 or n == 1 and (p.freeAt and 0.15 or 0.6) or n == 2 and 2 or 4)
      Note("%s %s (%d)  t=%.2f", p.queueExpired and "queued without cast ACK" or "refused", Journal.action(p.key), n, Journal.comboTime(now))
    end
    OrderControl.forgetField(p)
    if p.onRefuse then p.onRefuse(now) end
    return false
  end
  return true
end

local function pendingBusy(s, now)
  local busy = false
  for i = #s.inflight, 1, -1 do
    local p = s.inflight[i]
    if not open(s, p, now) then
      table.remove(s.inflight, i)
      if s.pending == p then s.pending = nil end
    elseif OrderControl.waiting(p, now) then
      busy = true
    end
  end
  return busy
end

local function inFlight(s, key)
  for _, p in ipairs(s.inflight) do
    if p.key == key then return true end
  end
  return false
end

local function usable(u, s, ab, now)
  local key = ab and Try(Ability.GetName, ab) or ""
  return ab ~= nil and ab ~= false and castable(u, ab) and now >= (s.backoff[key] or 0) and not inFlight(s, key)
end
local function useItem(u, s, name, now, every)
  if name == "item_manta" and not on(has(u, Spec.DOUBLE_MOD) and ui.mantaD or ui.mantaH) then return nil end
  if now - (s.castAt[name] or -100) <= (every or 0.8) then return nil end
  local it = item(u, name)
  if it and usable(u, s, it, now) then return it end
  return nil
end

local function fluxReach(u, flux)
  local lvl = Try(Ability.GetLevel, flux) or 1
  local r = lvl <= 1 and 625 or lvl == 2 and 700 or lvl == 3 and 775 or 850
  local talent = Try(NPC.GetAbility, u, "special_bonus_unique_arc_warden_5")
  if talent and (Try(Ability.GetLevel, talent) or 0) > 0 then r = r + 200 end
  local actual=Try(Ability.GetCastRange,flux) or 0
  if G.closeZone and G.closeZone.locked and G.closeZone.main==u then
    return (actual>0 and actual or r)+castBonus(u)
  end
  return math.max(r,actual)+castBonus(u)+50
end

local Forecast={}
function Forecast.value(ab,keys,default)
  if ab then
    for _,k in ipairs(keys) do
      local n=tonumber(Try(Ability.GetLevelSpecialValueFor,ab,k))
      if n and math.abs(n)>0 then return math.abs(n) end
    end
  end
  return default
end
Forecast.slows={
  arc_warden_flux={"movement_speed_slow","slow","move_speed_slow_pct"},
  arc_warden_spark_wraith={"move_speed_slow_pct","movement_speed_slow","spark_wraith_slow","movement_speed_slow_pct","movespeed_slow","slow_amount","slow"},
  item_diffusal_blade={"slow","movement_slow","movement_speed_slow"},
  item_disperser={"slow","movement_slow"},
  item_ethereal_blade={"blast_movement_slow","ethereal_movement_slow","movement_slow"},
  item_shivas_guard={"blast_movement_speed","blast_slow"},
  item_blood_grenade={"movespeed_slow","movement_slow","movement_speed_slow"},
  phantom_assassin_stifling_dagger={"move_slow"},
  phantom_lancer_spirit_lance={"movement_speed_pct"},
  queenofpain_shadow_strike={"movement_slow"},
  skywrath_mage_concussive_shot={"movement_speed_pct"},
  ogre_magi_ignite={"slow_movement_speed_pct"},
  bounty_hunter_shuriken_toss={"slow"},
  winter_wyvern_splinter_blast={"bonus_movespeed"},
  venomancer_noxious_plague={"movement_slow"},
  tidehunter_gush={"movement_speed"},
  viper_viper_strike={"bonus_movement_speed"},
  spectre_spectral_dagger={"bonus_movespeed"},
  lich_frost_nova={"slow_movement_speed"},
  item_nullifier={"slow_pct","slow"}
}
function Forecast.rate(ab,key)
  local names=Forecast.slows[key]
  local v=names and Forecast.value(ab,names,0) or 0
  if v>100 then v=0 end
  return math.min(1,v/100)
end
function Forecast.path(p,dx,dy,length)
  local dest=Vector(p.x+dx*length,p.y+dy*length,p.z)
  if not GridNav or not GridNav.IsTraversable then return dest end
  local last=p
  local steps=math.max(1,math.ceil(length/50))
  for i=1,steps do
    local k=length*i/steps
    local q=Vector(p.x+dx*k,p.y+dy*k,p.z)
    if Try(GridNav.IsTraversable,q)==false then return last end
    last=q
  end
  return dest
end
function Forecast.travel(speed,held,arm,events)
  local t,travel=math.min(held,arm),0
  while t<arm do
    local untilT,r,cap=arm,1,550
    for _,e in ipairs(events) do
      if e.start>t then untilT=math.min(untilT,e.start)
      elseif e.stop>t then
        untilT=math.min(untilT,e.stop)
        r=r*e.factor
        if e.cap then cap=math.min(cap,e.cap) end
      end
    end
    travel=travel+(untilT-t)*math.max(0,math.min(cap,speed*r))
    t=untilT
  end
  return travel
end
function Forecast.clearPath(h,point,radius)
  if not NPCs or not NPCs.InRadius or not Enum.TeamType then return false end
  local team=teamOf(h)
  if not team or not Enum.TeamType.TEAM_FRIEND then return false end
  local list=Try(NPCs.InRadius,point,radius,team,Enum.TeamType.TEAM_FRIEND,false,true)
  if not list then return false end
  for _,other in ipairs(list) do
    if other~=h and alive(other) and not Try(NPC.IsStructure,other) and not Try(NPC.IsWard,other)
      and not Try(NPC.IsCourier,other) then return false end
  end
  return true
end
Forecast.control={
  item_rod_of_atos={"duration"}, item_gungir={"duration"},
  item_abyssal_blade={"stun_duration"}, item_sheepstick={"sheep_duration"},
  sven_storm_bolt={"bolt_stun_duration"}, vengefulspirit_magic_missile={"magic_missile_stun"},
  skeleton_king_hellfire_blast={"blast_stun_duration"}, dragon_knight_dragon_tail={"stun_duration"},
  chaos_knight_chaos_bolt={"stun_min"}, naga_siren_ensnare={"duration"},
  witch_doctor_paralyzing_cask={"hero_duration"}, gyrocopter_homing_missile={"stun_duration"}
}
Forecast.durations={
  arc_warden_spark_wraith={"slow_duration","ministun_duration"},
  item_shivas_guard={"blast_debuff_duration"}, item_blood_grenade={"debuff_duration"},
  item_nullifier={"mute_duration"}, item_disperser={"enemy_effect_duration"},
  item_diffusal_blade={"purge_slow_duration"},spectre_spectral_dagger={"hero_path_duration"}
}
Forecast.channels={
  enigma_black_hole=4,windrunner_powershot=1,pudge_dismember=2.75,
  crystal_maiden_freezing_field=10
}
function Forecast.phaseLeft(ab,now)
  local cp=tonumber(Try(Ability.GetCastPoint,ab)) or 0
  if cp<=0 then return 0 end
  local at=tonumber(Try(Ability.GetCastStartTime,ab))
  if not at or at<=0 then return cp end
  if at>now then return math.min(cp,at-now) end
  return math.max(0,at+cp-now)
end
function Forecast.channelTime(ab)
  local key=Try(Ability.GetName,ab)
  return Forecast.value(ab,{"AbilityChannelTime","channel_time","channel_duration"},Forecast.channels[key] or 0)
end
function Forecast.pause(h,now,arm)
  local flags=Enum.AbilityBehavior or {}
  local mobile=Spec.IMMEDIATE | (flags.DOTA_ABILITY_BEHAVIOR_DONT_CANCEL_MOVEMENT or 8388608)
  local channel=Try(NPC.GetChannellingAbility,h)
  if channel and Try(NPC.IsChannellingAbility,h)~=false then
    if Try(NPC.IsRunning,h) or Forecast.value(channel,{"can_move"},0)>0 then return 0 end
    local start=tonumber(Try(Ability.GetChannelStartTime,channel))
    local duration=Forecast.channelTime(channel)
    if duration<=0 or not start or start<=0 then return arm end
    return math.max(0,math.min(arm,start+duration-now))
  end
  if not Ability.IsInAbilityPhase then return 0 end
  local left=0
  for i=0,15 do
    local ab
    if i<10 then ab=Try(NPC.GetAbilityByIndex,h,i)
    else ab=Try(NPC.GetItemByIndex,h,i-10) end
    if ab and Try(Ability.IsInAbilityPhase,ab)==true then
      local b=toInteger(Try(Ability.GetBehavior,ab)) or 0
      if (b & mobile)==0 and Forecast.value(ab,{"can_move"},0)==0 then
        local remain=Forecast.phaseLeft(ab,now)
        if (b & (flags.DOTA_ABILITY_BEHAVIOR_CHANNELLED or 128))~=0 then remain=remain+Forecast.channelTime(ab) end
        left=math.max(left,remain)
      end
    end
  end
  return math.min(arm,left)
end
function Forecast.stopped(h,now)
  local left=stateLeft(h,{MS().MODIFIER_STATE_STUNNED,MS().MODIFIER_STATE_ROOTED,MS().MODIFIER_STATE_NIGHTMARED})
  for _,name in ipairs(Spec.HOLD_MODS) do
    if name~="modifier_sheepstick_debuff" then
      local mod=Try(NPC.GetModifier,h,name)
      local untilAt=mod and Try(Modifier.GetDieTime,mod)
      if type(untilAt)=="number" then left=math.max(left,untilAt-now) end
    end
  end
  return left
end
function Forecast.release(effect,now)
  local c=effect.cast
  if c.confirmed then return c.confirmedAt end
  if c.queueExpired or (c.queueSeen and not c.queueGoneAt) or not alive(c.actor) then return end
  local state=effect.state
  if not state or U[idx(c.actor)]~=state then return end
  local pending=false
  for _,entry in ipairs(state.inflight) do if entry==c then pending=true break end end
  if not pending then return end
  if c.queuedAfter and not c.queuedAfter.confirmed then return end
  if Try(Ability.IsInAbilityPhase,c.ab)==true then
    c.forecastPhase=true
    return now+Forecast.phaseLeft(c.ab,now)
  end
  if (Try(Ability.GetCooldown,c.ab) or 0)>(c.cd0 or 0)+0.01 then return now end
  if c.phaseSeen or c.forecastPhase then return end
  if hasState(c.actor,MS().MODIFIER_STATE_STUNNED) or hasState(c.actor,MS().MODIFIER_STATE_HEXED) then return end
  if c.key:sub(1,5)=="item_" then
    if hasState(c.actor,MS().MODIFIER_STATE_MUTED) then return end
  elseif hasState(c.actor,MS().MODIFIER_STATE_SILENCED) then return end
  local expected=(c.queueGoneAt or c.sentAt)+c.cp+Spec.LATENCY
  if expected>=now then return expected end
end
function Forecast.payload(ab,key,default)
  local names=Forecast.control[key]
  local duration=Forecast.value(ab,names or Forecast.durations[key] or {"slow_duration","duration","AbilityDuration"},default or 0)
  if duration<=0 then return end
  local factor=names and 0 or 1-Forecast.rate(ab,key)
  local cap
  if key=="item_sheepstick" then
    cap=Forecast.value(ab,{"sheep_movement_speed"},140)
    factor=1
  elseif factor>=1 then return end
  return {key=key,duration=duration,factor=factor,cap=cap}
end
function Forecast.flightTime(p,dx,dy,speed,held,events,origin,launch,velocity,arm)
  if launch>=arm then return launch end
  if not velocity or velocity<=0 then return launch end
  local lo,hi=math.max(0,launch),arm
  if launch<0 and dist(p,origin)<=-launch*velocity then return launch+dist(p,origin)/velocity end
  for _=1,10 do
    local mid=(lo+hi)/2
    local length=Forecast.travel(speed,held,mid,events)
    local x,y=p.x+dx*length-origin.x,p.y+dy*length-origin.y
    if x*x+y*y>((mid-launch)*velocity)^2 then lo=mid else hi=mid end
  end
  return hi
end
function Forecast.add(events,e,at,arm)
  if at>=arm or at+e.duration<=0 then return end
  events[#events+1]={key=e.key,start=math.max(0,at),stop=at+e.duration,factor=e.factor,cap=e.cap}
end

local Aid={}
function Aid.watch(u)
  if u and (u==G.aidMain or u==G.aidDouble) then return U[idx(u)] end
end

function Aid.record(s,source,ab,handle,now,eta,melee)
  local hits=s.hits or {}
  s.hits=hits
  for i=#hits,1,-1 do
    local old=hits[i]
    if old.at<now-0.04 or (handle and handle~=0 and old.handle==handle)
      or (melee and old.melee and old.source==source) then table.remove(hits,i) end
  end
  if #hits>=32 then table.remove(hits,1) end
  hits[#hits+1]={source=source,ab=ab,handle=handle,at=now+eta,melee=melee}
end

function Aid.projectile(data,s)
  local u,source=data.target,data.source
  if not source or teamOf(source)==teamOf(u) or not (data.isAttack or data.ability) then return end
  local a,b=pos(source),pos(u)
  local speed=tonumber(data.moveSpeed) or 0
  if speed<=0 then speed=tonumber(data.original_move_speed) or 0 end
  local now=Try(GameRules.GetGameTime)
  if not now or not a or not b or speed<=0 then return end
  local ab
  if not data.isAttack then ab=data.ability end
  Aid.record(s,source,ab,data.handle,now,dist(a,b)/speed,false)
end

function Script.OnUnitAnimation(data)
  if not (G.aidMain or G.aidDouble) or not data or not data.unit then return end
  local src=data.unit
  if type(data.sequenceName)~="string" or not data.sequenceName:lower():find("attack",1,true) then return end
  local u=apiAttackTarget(src)
  local s=Aid.watch(u)
  if not s or teamOf(src)==teamOf(u) or Try(NPC.IsRanged,src)~=false then return end
  local now=Try(GameRules.GetGameTime)
  local eta=tonumber(data.castpoint) or 0
  if eta<=0 then eta=Try(NPC.GetAttackAnimPoint,src) or 0 end
  if now and eta>0 and eta<=2 then Aid.record(s,src,nil,nil,now,eta,true) end
end

function Aid.landed(data,s)
  if not s.hits then return end
  local best,dt
  local now=Try(GameRules.GetGameTime) or G.lastNow
  for i,e in ipairs(s.hits) do
    if e.source==data.source and e.ab==data.ability then
      local gap=math.abs(now-e.at)
      if not dt or gap<dt then best,dt=i,gap end
    end
  end
  if best then table.remove(s.hits,best) end
end

function Aid.damage(e,u)
  local base,kind
  if e.ab then
    base=Try(Ability.GetDamage,e.ab) or 0
    if base<=0 then base=Forecast.value(e.ab,{"damage","ability_damage","impact_damage"},0) end
    kind=Try(Ability.GetDamageType,e.ab) or 2
  else
    if hasState(u,MS().MODIFIER_STATE_ATTACK_IMMUNE) then return 0 end
    base=Try(NPC.GetTrueMaximumDamage,e.source) or Try(NPC.GetTrueDamage,e.source) or 0
    kind=1
  end
  if kind==1 then base=base*(Try(NPC.GetArmorDamageMultiplier,u) or 1)
  elseif kind~=4 then base=base*(Try(NPC.GetMagicalArmorDamageMultiplier,u) or 0.75) end
  return math.max(0,base)
end

function Aid.incoming(u,s,now)
  local hits=s.hits
  if not hits or #hits==0 then return 0 end
  local lead=Spec.LATENCY+OrderControl.orderGap(s)+0.04
  if NetChannel and Enum.Flow and Enum.Flow.FLOW_OUTGOING then
    local ping=Perf.avg(Enum.Flow.FLOW_OUTGOING)
    if type(ping)=="number" then lead=math.min(0.45,math.max(lead,ping+0.08+OrderControl.orderGap(s))) end
  end
  local total=0
  for i=#hits,1,-1 do
    local e=hits[i]
    if now>e.at+0.04 or e.melee and (not alive(e.source) or apiAttackTarget(e.source)~=u or Try(NPC.IsAttacking,e.source)==false) then
      table.remove(hits,i)
    elseif e.at<=now+lead then
      total=total+Aid.damage(e,u)
    end
  end
  return total
end


function Script.OnProjectile(data)
  if type(data)~="table" then return end
  local s=Aid.watch(data.target)
  if s then Aid.projectile(data,s) return end
  if data.isAttack or not data.target or not data.source or not data.ability then return end
  local key=Try(Ability.GetName,data.ability)
  if not Forecast.control[key] and not Forecast.slows[key] then return end
  if not on(ui.enabled) or not (on(ui.sparkH) or on(ui.sparkD)) then return end
  local me=Try(Heroes.GetLocal)
  local h=data.target
  if not me or Try(NPC.GetUnitName,me)~=Spec.ARC or not alive(h) or not visible(h)
    or teamOf(data.source)~=teamOf(me) or teamOf(h)==teamOf(me)
    or (h~=G.target and not Try(NPC.IsHero,h)) then return end
  local now=Try(GameRules.GetGameTime)
  local speed=tonumber(data.moveSpeed) or 0
  if speed<=0 then speed=tonumber(data.original_move_speed) or 0 end
  local origin=pos(data.source)
  if not now or not origin or speed<=0 then return end
  local e=Forecast.payload(data.ability,key)
  if not e then return end
  local flights=G.sparkFlights or {}
  G.sparkFlights=flights
  for i=#flights,1,-1 do
    local old=flights[i]
    if old.expires<=now or (data.handle and data.handle~=0 and old.handle==data.handle) then
      table.remove(flights,i)
    end
  end
  if #flights>=16 then table.remove(flights,1) end
  e.target,e.source,e.handle=h,data.source,data.handle
  e.origin,e.launch,e.velocity=origin,now,speed
  local expiry=tonumber(data.expireTime)
  e.expires=expiry and expiry>now and math.min(now+8,expiry) or now+8
  flights[#flights+1]=e
end

Forecast.speeds={
  item_ethereal_blade=Spec.ETHEREAL_SPEED,item_rod_of_atos=1500,item_gungir=1500,
  item_nullifier=1800,item_shivas_guard=400,item_blood_grenade=1100
}
function Forecast.pending(effect,now,h)
  local cast=effect.cast
  local key=cast.key
  local release=Forecast.release(effect,now)
  if not release or cast.breakLinken or (cast.aimed and cast.target~=h) then return end
  local ab=cast.ab
  if key=="arc_warden_flux" and not Forecast.clearPath(h,pos(h),Forecast.value(ab,{"search_radius"},225)) then return end
  local e=Forecast.payload(ab,key,effect.duration)
  if not e then return end
  e.launch=release
  if Forecast.speeds[key] then
    e.origin=effect.origin or pos(cast.actor)
    if not e.origin then return end
    e.velocity=Forecast.value(ab,{"projectile_speed","blast_speed","speed"},Forecast.speeds[key])
    if key=="item_gungir" or key=="item_blood_grenade" then
      e.point=cast.where
      if not e.point then return end
      e.radius=Forecast.value(ab,{"radius"},key=="item_gungir" and 340 or 300)
      e.launch=e.launch+dist(e.origin,e.point)/e.velocity
      e.velocity=nil
    elseif key=="item_shivas_guard" then
      e.point=e.origin
      e.radius=Forecast.value(ab,{"blast_radius"},840)
    end
  end
  return e
end

function Forecast.events(h,now,arm,actual,dx,dy,held)
  dx,dy,held=dx or 0,dy or 0,held or 0
  local events,active,incoming={},{},{}
  local base=tonumber(Try(NPC.GetBaseSpeed,h)) or actual
  local p=pos(h)
  if Modifier and Modifier.GetAbility and NPC.GetModifiers then
    for _,m in ipairs(Try(NPC.GetModifiers,h) or Perf.empty) do
      local ab=Try(Modifier.GetAbility,m)
      local key=ab and Try(Ability.GetName,ab)
      if (Forecast.slows[key] or Forecast.control[key]) and not active[key] and Try(Modifier.IsDebuff,m)~=false then
        local die=Try(Modifier.GetDieTime,m)
        if not die or die<=0 or die>now then
          active[key]=true
          local rate=Forecast.rate(ab,key)
          if die and die>now and die<now+arm and actual>0 and actual<base and (rate>0 or key=="item_sheepstick") then
            local factor=key=="item_sheepstick" and base/actual or math.min(base/actual,1/math.max(0.1,1-rate))
            events[#events+1]={start=die-now,stop=arm,factor=factor}
          end
        end
      end
    end
  end
  if not p or debuffImmune(h) then return events,active end
  local shield=Try(NPC.IsLinkensProtected,h) or counterspell(h)
  local flights=G.sparkFlights
  local seen={}
  if flights then
    for i=#flights,1,-1 do
      local e=flights[i]
      if now>=e.expires or now<e.launch then
        table.remove(flights,i)
      elseif e.target==h then
        if (now-e.launch)*e.velocity>=dist(e.origin,p) then
          table.remove(flights,i)
        elseif not active[e.key] and not shield then
          incoming[#incoming+1]=e
          seen[e.key]=true
        end
      end
    end
  end
  local state=G.fights[idx(h)]
  if state and state.target==h and state.effects then
    for _,effect in pairs(state.effects) do
      local cast=effect.cast
      local key=cast.key
      if (Forecast.slows[key] or Forecast.control[key]) and key~="arc_warden_spark_wraith"
        and not effect.observed and not active[key] and not seen[key] and not (shield and cast.aimed) then
        local e=Forecast.pending(effect,now,h)
        if e then incoming[#incoming+1]=e end
      end
    end
  end
  local applied={}
  for _,e in ipairs(incoming) do
    e.at=e.launch-now
    if e.velocity then e.at=e.at+dist(e.origin,p)/e.velocity end
  end
  if #incoming>1 then table.sort(incoming,function(a,b) return a.at<b.at end) end
  for _,e in ipairs(incoming) do
    local at=e.launch-now
    if e.velocity then at=Forecast.flightTime(p,dx,dy,actual,held,events,e.origin,at,e.velocity,arm) end
    if at>=-0.08 and at<arm and (not applied[e.key] or e.factor==0) then
      local hit=true
      if e.point then
        local dest=Forecast.path(p,dx,dy,Forecast.travel(actual,held,math.max(0,at),events))
        hit=dist(dest,e.point)<=e.radius
      end
      if hit then
        Forecast.add(events,e,at,arm)
        applied[e.key]=true
      end
    end
  end
  return events,active,applied
end

function Forecast.aim(h,now,p,dx,dy,speed,held,arm,range,u,search)
  local events,active,applied={},{},nil
  if speed>0 then events,active,applied=Forecast.events(h,now,arm,speed,dx,dy,held) end
  local q=G.fights[idx(h)]
  local last=q and q.target==h and q.spark
  local previous
  local release=last and Forecast.release(last,now)
  if release and not active.arc_warden_spark_wraith and not (applied and applied.arc_warden_spark_wraith) then
    local t=release+last.activation-now
    if t>=-0.5 and t<arm then
      local expected=Forecast.path(p,dx,dy,Forecast.travel(speed,held,math.max(0,t),events))
      local separation=dist(expected,last.point)
      local uncertainty=math.max(0,t-held)*speed*0.65
      local bound=dist(p,last.point)+math.max(0,t-held)*550
      local clear=Forecast.clearPath(h,last.point,last.search)
      previous=math.max(0,math.min(99,math.floor(100*(last.search-separation)/math.max(1,uncertainty))))
      if clear and bound<=last.search and t>=0 then previous=100 end
      if not clear or debuffImmune(h) then previous=math.min(previous,60) end
      if not last.cast.confirmed then previous=math.min(previous,90) end
      if previous>=85 then
        local hit=Forecast.flightTime(p,dx,dy,speed,held,events,last.point,t,last.projectile,arm)
        if hit>0 and hit<arm and last.slow>0 then
          events[#events+1]={start=hit,stop=hit+last.duration,factor=1-last.slow*previous/100}
        end
      end
    end
  end
  local length=Forecast.travel(speed,held,arm,events)
  local pred=Forecast.path(p,dx,dy,length)
  local up=pos(u)
  local aim=dist(up,pred)>range-10 and toward(up,pred,math.max(0,range-10)) or pred
  local offset=dist(aim,pred)
  local uncertainty=math.max(1,length*0.65, speed==0 and math.max(0,arm-held)*320 or 0)
  local score=math.max(0,math.min(99,math.floor(100*(search-offset)/uncertainty)))
  if not Forecast.clearPath(h,aim,search) then score=math.min(score,60)
  elseif dist(p,aim)+math.max(0,arm-held)*550<=search then score=100 end
  return aim,pred,range,score,previous,#events,held
end
function Forecast.activation(spark)
  local delay=Forecast.value(spark,{"activation_delay","base_activation_delay"},Spec.SPARK_ARM)
  return delay<=5 and delay or Spec.SPARK_ARM
end
function Forecast.record(q,s,spark,point,activation,search,score,previous,count,held)
  local slow=Forecast.rate(spark,"arc_warden_spark_wraith")
  if slow==0 then slow=0.99 end
  local duration=Forecast.value(spark,{"slow_duration","ministun_duration"},0.4)
  local projectile=Forecast.value(spark,{"spark_wraith_speed","wraith_speed_base","projectile_speed"},550)
  q.spark={cast=s.pending,state=s,point=point,activation=activation,search=search,slow=slow,
    duration=math.min(3,duration),projectile=math.max(100,projectile)}
  if Journal.active then
    Note("spark estimate=%s previous=%s events=%d stopped=%.2f",
      Journal.value(score),Journal.value(previous),count or 0,held or 0)
  end
end

local function sparkAim(u,h,now,search)
  search=search or Spec.SPARK_SEARCH
  local p = pos(h)
  local spark = Try(NPC.GetAbility, u, "arc_warden_spark_wraith")
  local range = tonumber(Try(Ability.GetCastRange, spark)) or 0
  range = (range > 0 and range or Spec.SPARK_RANGE) + castBonus(u)
  local activation=Forecast.activation(spark)
  local cp = tonumber(Try(Ability.GetCastPoint, spark)) or 0.3
  local turn = Try(NPC.GetTimeToFacePosition, u, p) or 0
  local delay = Spec.LATENCY
  if NetChannel and Enum.Flow then
    local out = Perf.avg(Enum.Flow.FLOW_OUTGOING)
    local incoming = Perf.avg(Enum.Flow.FLOW_INCOMING)
    if type(out) == "number" and type(incoming) == "number" then delay = math.max(delay, out + incoming) end
  end
  for i = 1, 8 do
    local sample = ECHO[i]
    if sample and now >= sample.at and now - sample.at < 10 then delay = math.max(delay, sample.v) end
  end
  local arm = math.min(delay, 1) + turn + cp + activation
  local pause=Forecast.pause(h,now,arm)
  local held=math.max(Forecast.stopped(h,now),pause)
  if held >= arm then
    return Forecast.aim(h,now,p,0,0,0,held,arm,range,u,search)
  end
  local vx, vy = velocity(h, now)
  local speed = math.sqrt(vx * vx + vy * vy)
  local running = Try(NPC.IsRunning, h)
  local sample=G.track[idx(h)]
  if held>0 and running~=true and sample and sample.movingAt and now-sample.movingAt<1.25 then
    vx,vy=sample.moveX,sample.moveY
    speed=math.sqrt(vx*vx+vy*vy)
    running=true
  end
  if running == false or (speed < 20 and running ~= true) then
    return Forecast.aim(h,now,p,0,0,0,held,arm,range,u,search)
  end
  local moveSpeed = tonumber(Try(NPC.GetMoveSpeed, h)) or speed
  if speed < 20 then

    local front = Try(Entity.GetForwardPosition, h, 1)
    if not front or dist(front, p) < 0.001 then return Forecast.aim(h,now,p,0,0,0,held,arm,range,u,search) end
    vx, vy = front.x - p.x, front.y - p.y
    speed = math.sqrt(vx * vx + vy * vy)
  end
  local actual = math.min(550, moveSpeed > 0 and moveSpeed or speed)
  return Forecast.aim(h,now,p,vx/speed,vy/speed,actual,held,arm,range,u,search)
end

local function fieldOn(u)
  return has(u, "modifier_arc_warden_magnetic_field_evasion") or has(u, "modifier_arc_warden_magnetic_field_attack_speed")
end
local function inField(u, up, now)
  if fieldOn(u) then return true end
  for _, f in ipairs(G.fields) do
    if f.confirmed and now >= f.at and now - f.at < f.lasts and dist(up, f.pos) < Spec.FIELD_RADIUS - 50 then return true end
  end
  return false
end

local function addField(p, now, mf)
  local lasts = mf and tonumber(Try(Ability.GetLevelSpecialValueFor, mf, "duration")) or 0
  local f = { pos = p, at = now + 0.3, lasts = lasts > 0 and lasts or Spec.FIELD_LASTS }
  G.fields[#G.fields + 1] = f
  if #G.fields > 4 then table.remove(G.fields, 1) end
  return f
end

local function midasCreep(u, m, now, combo)
  local up, team = pos(u), teamOf(u)
  if not up or team == nil then return end
  local range = tonumber(Try(Ability.GetCastRange, m)) or 0
  range = (range > 0 and range or 570) + castBonus(u)
  local flags = toInteger(Try(Ability.GetTargetFlags,m) or 0) or 0
  local tf = Enum.TargetFlags or {}
  local noDom = tf.DOTA_UNIT_TARGET_FLAG_NOT_DOMINATED or 2048
  local noSummon = tf.DOTA_UNIT_TARGET_FLAG_NOT_SUMMONED or 4096
  local noAttackImmune = tf.DOTA_UNIT_TARGET_FLAG_NOT_ATTACK_IMMUNE or 16384
  local magicAllowed = tf.DOTA_UNIT_TARGET_FLAG_MAGIC_IMMUNE_ENEMIES or 16
  local states = MS()
  local best, priority, hp, maximum, distance = nil, -1, 0, 0, math.huge
  local function eligible(c)
    local id, ct = idx(c), teamOf(c)
    if id == 0 or not ct or ct == team or not alive(c) or not visible(c) then return end
    local claim = G.midasAt[id]
    if claim and claim.unit == c and now < claim.untilT then return end
    local lane = Try(NPC.IsLaneCreep,c) == true
    local name = Try(NPC.GetUnitName,c) or ""
    local dominated = (states.MODIFIER_STATE_DOMINATED and hasState(c,states.MODIFIER_STATE_DOMINATED))
      or has(c,"modifier_dominated") or has(c,"modifier_helm_of_the_dominator")
    local neutral = ct == 4 and not dominated
    local owner = Try(NPC.GetOwnerNPC,c) or Try(Entity.GetOwner,c)
    local owned = owner and owner ~= c and (Try(Entity.IsHero,owner) == true or Try(NPC.IsHero,owner) == true)
    local wolf = name:find("^npc_dota_lycan_wolf") ~= nil
    local creep = Try(NPC.IsCreep,c) == true or lane or name:find("^npc_dota_neutral_") or wolf
    local summon = not dominated and (wolf or owned or (not lane and not neutral and creep))
    if not (creep or dominated or (combo and owned and has(c,"modifier_kill"))) then return end
    if states.MODIFIER_STATE_UNTARGETABLE and hasState(c,states.MODIFIER_STATE_UNTARGETABLE) then return end
    if not combo and (summon or dominated) then return end
    if not combo and not lane and not neutral then return end
    if (dominated and (flags & noDom) ~= 0) or (summon and (flags & noSummon) ~= 0) then return end
    if Try(NPC.IsAncient,c) == true or Try(NPC.IsBoss,c) == true or Try(NPC.IsRoshan,c) == true
      or Try(NPC.IsTormentor,c) == true or Try(NPC.IsHero,c) == true or Try(Entity.IsHero,c) == true
      or Try(NPC.IsConsideredHero,c) == true or Try(NPC.IsIllusion,c) == true or Try(NPC.IsWard,c) == true
      or Try(NPC.IsCourier,c) == true or Try(NPC.IsStructure,c) == true or Try(NPC.IsWaitingToSpawn,c) == true
      or hasState(c,states.MODIFIER_STATE_INVULNERABLE) or hasState(c,states.MODIFIER_STATE_OUT_OF_GAME)
      or hasState(c,states.MODIFIER_STATE_UNSELECTABLE)
      or ((flags & noAttackImmune) ~= 0 and hasState(c,states.MODIFIER_STATE_ATTACK_IMMUNE))
      or ((flags & magicAllowed) == 0 and hasState(c,states.MODIFIER_STATE_MAGIC_IMMUNE)) then return end
    return (combo and (summon or dominated)) and 1 or 0
  end
  for id,r in pairs(G.midasAt) do
    if now >= r.untilT or not alive(r.unit) then G.midasAt[id] = nil end
  end
  for _,c in ipairs(Try(NPCs.InRadius,up,range,team,Enum.TeamType.TEAM_BOTH,true,true) or Perf.empty) do
    local rank = eligible(c)
    if rank and rank >= priority then
      local cp = pos(c)
      local d = cp and dist(up,cp) or math.huge
      local cur, mh = Try(Entity.GetHealth,c) or 0, Try(Entity.GetMaxHealth,c) or 0
      if d <= range and cur > 0 and (rank > priority or cur > hp or (cur == hp and
          (mh > maximum or (mh == maximum and d < distance)))) then
        best, priority, hp, maximum, distance = c, rank, cur, mh, d
      end
    end
  end
  return best,hp,priority
end
local function midas(u, s, now, context)
  local m = useItem(u,s,"item_hand_of_midas",now,0.8)
  if not m then return false end
  local c,hp,rank = midasCreep(u,m,now,context == "combo")
  if not c then return false end
  local label = string.format("item_hand_of_midas (%s, %s, hp %d)",rank == 1 and "summon" or context,
    Try(NPC.GetUnitName,c) or "creep",math.floor(hp))
  if not send(u,s,m,label,c,nil,now) then return false end
  local id, claims = idx(c), G.midasAt
  local r = {unit=c,untilT=now+math.max(6,s.pending.cp+4)}
  claims[id] = r
  s.pending.freeAt = nil
  s.pending.onConfirm = function(at) r.untilT = at+1 end
  s.pending.onRefuse = function() if claims[id] == r then claims[id] = nil end end
  return true
end

local function attack(u, s, h, now, d, ar)

  if has(h, Spec.ETHEREAL_MOD) and d > ar + 50 and not hasState(u, MS().MODIFIER_STATE_ROOTED)
    and not (G.closeZone and G.closeZone.locked and G.closeZone.main==u)
    and now - (s.etherealWalkAt or -100) > 0.3 then
    local goal = toward(pos(u), pos(h), d - math.max(0, ar - 50))
    if direct(u, ORDER.move, nil, goal, nil) or OrderControl.orderCall(u, NPC.MoveTo, u, goal, false, false, false, false, "arcw_lua") then
      s.etherealWalkAt, s.attackSentAt = now, nil
      s.nextOrder = now
    end
    return
  end
  if hasState(h, MS().MODIFIER_STATE_ATTACK_IMMUNE) or hasState(u, MS().MODIFIER_STATE_DISARMED) then return end
  local actual = apiAttackTarget(u)
  local same = actual == h or (actual == nil and s.attackTarget == h)
  local up = pos(u)
  if same and d <= ar + 120 and Try(NPC.IsAttacking, u) == true then
    s.lastAttackAt, s.attackTarget, s.attackCastAt = now, h, s.lastCastAt
    s.attackSentAt = s.attackSentAt or now
    s.attackPos, s.attackProgressAt = up, now
    return
  end
  local first = s.attackSentAt == nil or s.attackTarget ~= h
  local elapsed = now - (s.attackSentAt or -100)
  local grace = 0.4
  if NetChannel and Enum.Flow then
    local out = Perf.avg(Enum.Flow.FLOW_OUTGOING)
    local incoming = Perf.avg(Enum.Flow.FLOW_INCOMING)
    if type(out) == "number" and out >= 0 then
      grace = math.min(1.5, math.max(grace, out + (type(incoming) == "number" and math.max(0, incoming) or out) + 0.15))
    end
  end
  local resume = (s.lastCastAt or -100) > (s.attackCastAt or -100)
  if not first and not resume then
    if elapsed < grace then return end
    if same and Try(NPC.IsRunning, u) == true then
      if up and (s.attackPos == nil or dist(up, s.attackPos) >= 12) then s.attackPos, s.attackProgressAt = up, now end
      if now - (s.attackProgressAt or now) < 0.8 then return end
    end
    local cycle = math.max(0.1, Try(NPC.GetSecondsPerAttack, u, false) or 1)
    if d <= ar + 120 and (actual == nil or actual == h) and now - (s.lastAttackAt or -100) < cycle + 0.15 then return end
  end
  if not first then
    local queue = Try(Humanizer and Humanizer.GetOrderQueue)
    for _, q in ipairs(type(queue) == "table" and queue or Perf.empty) do
      if q.unit == u and q.orderType == ORDER.attack and q.targetIndex == idx(h)
        and elapsed <= math.max(3, grace * 4) then return end
    end
  end
  local player = Try(Players.GetLocal)
  if player == nil or not OrderControl.attackOrder(player, u, h) then return end
  s.attackSentAt, s.attackTarget, s.attackCastAt = now, h, s.lastCastAt
  s.attackPos, s.attackProgressAt = up, now
  s.nextOrder = now
end

local ClosePair = {}
function ClosePair.lensPair(up, now)
  local a, b
  for _, f in ipairs(G.fields) do
    if f.confirmed and now >= f.at and now - f.at < f.lasts and dist(up, f.pos) <= Spec.FIELD_RADIUS then
      if a == nil then a = f.pos elseif dist(a, f.pos) > 60 then b = f.pos end
    end
  end
  return a, b
end
function ClosePair.lensPoint(up, tp, reach, c1, c2)
  local pts = { up, tp }
  local cs, rs = { c1, c2, tp }, { Spec.FIELD_RADIUS, Spec.FIELD_RADIUS, reach }
  for i = 1, 3 do
    local d = dist(up, cs[i])
    if d > 0 then pts[#pts + 1] = Vector(cs[i].x + (up.x - cs[i].x) * rs[i] / d, cs[i].y + (up.y - cs[i].y) * rs[i] / d, up.z) end
  end
  for i = 1, 2 do
    for j = i + 1, 3 do
      local d = dist(cs[i], cs[j])
      if d > 0 and d <= rs[i] + rs[j] and d >= math.abs(rs[i] - rs[j]) then
        local x = (rs[i] ^ 2 - rs[j] ^ 2 + d * d) / (2 * d)
        local y = math.sqrt(math.max(0, rs[i] ^ 2 - x * x))
        local dx, dy = (cs[j].x - cs[i].x) / d, (cs[j].y - cs[i].y) / d
        for _, sg in ipairs(Perf.lists.sides) do
          pts[#pts + 1] = Vector(cs[i].x + x * dx - sg * y * dy, cs[i].y + x * dy + sg * y * dx, up.z)
        end
      end
    end
  end
  local best, bestD
  for _, q in ipairs(pts) do
    if dist(q, c1) <= Spec.FIELD_RADIUS and dist(q, c2) <= Spec.FIELD_RADIUS and dist(q, tp) <= reach
      and (bestD == nil or dist(up, q) < bestD) then best, bestD = q, dist(up, q) end
  end
  return best
end
function ClosePair.lensStay(u, s, h, now, up, tp, d, reach)
  if not on(ui.lens) or d <= reach or hasState(u, MS().MODIFIER_STATE_ROOTED) then return false end
  local c1, c2 = ClosePair.lensPair(up, now)
  if c2 == nil or dist(up, c1) > Spec.FIELD_RADIUS or dist(up, c2) > Spec.FIELD_RADIUS then return false end
  local goal = ClosePair.lensPoint(up, tp, reach, c1, c2)
  local kind = goal and ORDER.move or ORDER.hold
  goal = goal or up
  if s.lensKind == kind and now - (s.lensAt or -100) <= 0.5 and dist(goal, s.lensGoal) <= 60 then return true end
  local player = Try(Players.GetLocal)
  if player == nil then return false end
  local sent = direct(u, kind, nil, goal, nil)
  if not sent then
    if kind == ORDER.hold then sent = OrderControl.orderCall(u, Player.HoldPosition, player, u, false, false, false, "arcw_lua")
    else sent = OrderControl.orderCall(u, NPC.MoveTo, u, goal, false, false, false, false, "arcw_lua") end
  end
  if not sent then return false end
  s.lensKind, s.lensAt, s.lensGoal = kind, now, goal
  s.attackSentAt = nil
  s.nextOrder = now
  Note("%s %s  t=%.2f", kind == ORDER.hold and "hold" or "move", "stays in the field lens", Journal.comboTime(now))
  return true
end

local function canAct(u)
  return not hasState(u, MS().MODIFIER_STATE_STUNNED) and not hasState(u, MS().MODIFIER_STATE_HEXED)
    and not hasState(u, MS().MODIFIER_STATE_NIGHTMARED) and not hasState(u, MS().MODIFIER_STATE_OUT_OF_GAME)
    and not hasState(u, MS().MODIFIER_STATE_COMMAND_RESTRICTED) and Try(NPC.IsChannellingAbility, u) ~= true
    and not has(u, "modifier_teleporting")
end

local function targetable(h)
  return alive(h) and not hasState(h, MS().MODIFIER_STATE_INVULNERABLE) and not hasState(h, MS().MODIFIER_STATE_OUT_OF_GAME)
end

local function ready(u, s, now)

  return now >= s.nextOrder and not pendingBusy(s, now) and OrderControl.canSend(idx(u), now)
    and canAct(u) and OrderControl.guardOk(now) and OrderControl.budgetLeft(now)
end

local Entry={keys={"item_sheepstick","item_bloodthorn","item_orchid","arc_warden_flux"}}
function Entry.range(u,ab,key)
  local r=Try(Ability.GetCastRange,ab) or 0
  if r>0 then return r+castBonus(u) end
  if key=="arc_warden_flux" then return fluxReach(u,ab)-50 end
  return (key=="item_sheepstick" and 800 or 900)+castBonus(u)
end
function Entry.tool(u,role,key,mana)
  local ab
  if key=="arc_warden_flux" then
    if hasState(u,MS().MODIFIER_STATE_SILENCED) then return end
    ab=Try(NPC.GetAbility,u,key)
    if not ab or (Try(Ability.GetLevel,ab) or 0)<1 then return end
  else
    if not Plan.allows(role,key) or (role==Plan.main and Plan.waitControl(u,key)) or hasState(u,MS().MODIFIER_STATE_MUTED)
      or (role==Plan.main and G.smartOwner==u and G.smartLocks[key]) then return end
    ab=Try(NPC.GetItem,u,key,true)
  end
  if ab and castable(u,ab) and (Try(Ability.GetManaCost,ab) or 0)<=mana then return ab end
end
function Entry.choose(u,role,mana,d,itemsOnly)
  local best,rank
  for i,key in ipairs(Entry.keys) do
    if not itemsOnly or i<4 then
      local ab=Entry.tool(u,role,key,mana)
      if ab and d<=Entry.range(u,ab,key) then
        local n=i==4 and 999 or (role.custom and role.rank and role.rank[key]) or i
        if not rank or n<rank then best,rank=key,n end
      end
    end
  end
  return best
end
function Entry.blink(u,mana)
  if not on(ui.blinkD) or hasState(u,MS().MODIFIER_STATE_ROOTED) then return end
  for _,b in ipairs(Spec.BLINKS) do
    local ab=Entry.tool(u,Plan.clone,b[1],mana)
    if ab then return ab,b[1],Forecast.value(ab,{"blink_range"},b[2]) end
  end
end
function Entry.point(c,t,range,gap)
  local d=dist(c,t)
  local p=toward(c,t,math.min(range,d-gap))
  if not GridNav or Try(GridNav.IsTraversable,p)~=false then return p end
  local best,score
  local a=atan2(t.y-c.y,t.x-c.x)
  for j=0,3 do
    local len=math.max(0,math.min(range,d-gap)-j*64)
    for i=-6,6 do
      local b=a+i*math.pi/12
      local q=Vector(c.x+len*math.cos(b),c.y+len*math.sin(b),c.z)
      local diff=dist(q,t)
      if diff>=gap and (not best or diff<score) and Try(GridNav.IsTraversable,q)~=false then best,score=q,diff end
    end
  end
  return best
end
function Entry.plan(me,dbl,h,td,p,t,d)
  local mp=Try(NPC.GetMana,me) or 0
  if Entry.choose(me,Plan.main,mp,d) then return true end
  local u=alive(dbl) and dbl or me
  local mana=(Try(NPC.GetMana,u) or 0)-(u==me and (Try(Ability.GetManaCost,td) or 0) or 0)
  local key=Entry.choose(u,Plan.clone,mana,dist(p,t))
  local blink=false
  if not key then
    local ab,_,range=Entry.blink(u,mana)
    local q=ab and Entry.point(p,t,range,hulls(me,h))
    if q then key=Entry.choose(u,Plan.clone,mana-(Try(Ability.GetManaCost,ab) or 0),dist(q,t),true) end
    blink=true
  end
  if key then return true,{target=h,key=key,blink=blink} end
  return false
end

local function tempestPoint(u, h, d, ar, now)
  local c, current = pos(u), pos(h)
  if c == nil or current == nil or not visible(h) then return nil, "target unavailable" end
  local td = Try(NPC.GetAbility, u, "arc_warden_tempest_double")
  local raw = td and tonumber(Try(Ability.GetCastRange, td)) or 0
  local range = math.max(0, (raw > 0 and raw or 700) + castBonus(u) - (on(ui.tdAtTarget) and 0 or 16))
  local ahead = math.min(0.65, math.max(0, td and Try(Ability.GetCastPoint, td) or 0.15)
    + math.max(0, Try(NPC.GetTimeToFacePosition, u, current) or 0) + Spec.LATENCY)
  if not on(ui.tdAtTarget) then
    local offset=math.min(range,math.max(80,hulls(u,h)+16))
    local first=toward(c,current,offset)
    if not GridNav or Try(GridNav.IsTraversable,first)~=false then return first,"near main" end
    for i=0,11 do
      local a=i*math.pi/6
      local q=Vector(c.x+offset*math.cos(a),c.y+offset*math.sin(a),c.z)
      if Try(GridNav.IsTraversable,q)~=false then return q,"near main" end
    end
    if Try(GridNav.IsTraversable,c)~=false then return c,"on main" end
    return nil,"no ground by main"
  end
  local t = predict(h, now or G.lastNow, math.max(0, ahead - heldLeft(h)))
  local p=Entry.point(c,t,range,hulls(u,h))
  return p,"nearest ground",t
end

local comboSpawn = (function()
  local T = {}
  function T.wanted(dbl, h)
    if dbl == nil or not alive(dbl) then return true end
    local dp, tp = pos(dbl), pos(h)
    if dp == nil or tp == nil then return false end
    if D.life and D.life <= 2.5 then return true end
    return dist(dp, tp) > attackRange(dbl) + hulls(dbl, h) + 120
  end
  function T.start(me, s, dbl, h, now, d, ar)
    if D.manual or G.summon or now < math.max(G.summonRetryAt or -100, D.hookLease or -100, D.saveUntil or -100)
      or not T.wanted(dbl, h) then return false end
    local td = Try(NPC.GetAbility, me, "arc_warden_tempest_double")
    if not usable(me, s, td, now) then return false end
    local p, why, predicted = tempestPoint(me, h, d, ar, now)
    if p == nil then G.summonRetryAt = now + 0.2 return false end
    local arrival
    if predicted then
      local ok
      ok,arrival=Entry.plan(me,dbl,h,td,p,predicted,d)
      if not ok then return false end
    end
    if not send(me, s, td, "tempest double (" .. why .. ")", nil, p, now) then return false end
    local q = { old = dbl, born = D.bornAt, point = p, at = now, cast = s.pending }
    G.summon, G.pair, G.arrival, G.doubleAt = q, nil, arrival, -100
    if arrival then arrival.untilAt=now+2 end
    q.cast.freeAt = nil
    q.cast.onRefuse = function() q.failed = true end
    return true
  end
  function T.wait(me, dbl, now)
    local q = G.summon
    if q == nil then return false end
    pendingBusy(unitState(me), now)
    if q.failed then G.summon,G.arrival = nil,nil return false end
    if dbl then
      local born=dbl~=q.old or (D.bornAt and D.bornAt~=q.born and D.bornAt>=q.at-0.05)
      local arrived=q.cast.confirmed and pos(dbl) and dist(pos(dbl),q.point)<=160
      if born or arrived then
        if not born then U[idx(dbl)]=nil end
        if D.playerAt<=q.at then D.playerAt=-100 end
        G.summon=nil
        return false
      end
    end
    local deadline = OrderControl.castReplyWindow(q.cast, now)
    if deadline and now > math.max(deadline + 0.5, (q.cast.confirmedAt or q.at) + 0.8) then
      G.arrival=nil
      Note("double handoff timed out; combo keeps ownership")
      G.summon = nil
      return false
    end
    return true
  end
  return T
end)()

function ClosePair.fieldReady(u, s, now)
  local mf = Try(NPC.GetAbility, u, Spec.FIELD)
  if mf and not hasState(u, MS().MODIFIER_STATE_SILENCED) and usable(u, s, mf, now) then return mf end
  return nil
end

Spec.LENS_GAP = 200
function ClosePair.swingSpot(hp, a)
  local d, r = dist(hp, a.p), math.max(a.r, 100) + 30
  if d > r and d > 1 then return Vector(hp.x + (a.p.x - hp.x) / d * r, hp.y + (a.p.y - hp.y) / d * r, a.p.z) end
  return a.p
end
function ClosePair.inCircle(p, c) return c ~= nil and dist(p, c) <= Spec.FIELD_RADIUS + 40 end

function ClosePair.singleField(hp, spots, other)
  local best, bestHits, bestD = hp, math.huge, 0
  for _, d in ipairs(Perf.lists.offsets) do
    for k = 0, (d > 0 and 23 or 0) do
      local a = k * math.pi / 12
      local c = Vector(hp.x + math.cos(a) * d, hp.y + math.sin(a) * d, hp.z)
      if other == nil or dist(c, other) >= 120 then
        local hits = 0
        for _, sp in ipairs(spots) do
          local at = ClosePair.swingSpot(hp, sp)
          if ClosePair.inCircle(at, c) and (other == nil or ClosePair.inCircle(at, other)) then hits = hits + 1 end
        end
        if hits < bestHits or (hits == bestHits and d < bestD) then best, bestHits, bestD = c, hits, d end
      end
    end
  end
  return best, (#spots == 0) and 0 or bestHits
end

function ClosePair.lensToward(hp, spots, toward)
  local want = atan2(toward.y - hp.y, toward.x - hp.x)
  local best, bestScore, bestHits = want, math.huge, 0
  for k = 0, 23 do
    local a = want + k * math.pi / 24
    local ux, uy = math.cos(a), math.sin(a)
    local c1 = Vector(hp.x + ux * Spec.LENS_GAP, hp.y + uy * Spec.LENS_GAP, hp.z)
    local c2 = Vector(hp.x - ux * Spec.LENS_GAP, hp.y - uy * Spec.LENS_GAP, hp.z)
    local hits = 0
    for _, sp in ipairs(spots) do
      local at = ClosePair.swingSpot(hp, sp)
      if ClosePair.inCircle(at, c1) and ClosePair.inCircle(at, c2) then hits = hits + 1 end
    end
    local off = math.abs((a - want + math.pi / 2) % math.pi - math.pi / 2)
    if hits * 10 + off < bestScore then best, bestScore, bestHits = a, hits * 10 + off, hits end
  end
  return Vector(hp.x + math.cos(best) * 100, hp.y + math.sin(best) * 100, hp.z), bestHits
end

function ClosePair.preparePair(me, dbl, dir, now)
  if G.pair or dbl == nil or dir == nil or not alive(me) or now - D.playerAt < 0.45 then return end
  local hp, dp = pos(me), pos(dbl)
  if hp == nil or dp == nil then return end
  local hs, ds = unitState(me), unitState(dbl)
  if fieldOn(me)
    or pendingBusy(hs, now) or pendingBusy(ds, now) or not canAct(me) or not canAct(dbl)
    or not ClosePair.fieldReady(me, hs, now) or not ClosePair.fieldReady(dbl, ds, now) then
    return
  end
  local l = dist(hp, dir)
  if l <= 0 then return end
  local ox, oy = Spec.LENS_GAP * (dir.x - hp.x) / l, Spec.LENS_GAP * (dir.y - hp.y) / l
  local a, b = Vector(hp.x + ox, hp.y + oy, hp.z), Vector(hp.x - ox, hp.y - oy, hp.z)
  if dist(dp, b) < dist(dp, a) then a, b = b, a end
  if dist(dp, a) > 875 or dist(hp, b) > 875 then return end
  G.pair = { hero = b, double = a, at = now, heroDone = false, doubleDone = false }
  Note("field pair  t=%.2f", Journal.comboTime(now))
end

function ClosePair.check(me, dbl, now)
  local p = G.pair
  if p == nil then return end
  local hp = pos(me)
  if p.close and (not G.heroIn or not G.closeEnemies or #G.closeEnemies==0
    or p.actor~=dbl or p.birth~=D.bornAt or p.main~=me or not alive(me)
    or now-p.at>0.5 or not p.heroDone or now-D.playerAt<0.45) then
    G.pair=nil
    return
  end
  if dbl == nil or hp == nil or (p.heroDone and p.doubleDone) or now - p.at > 8
    or (not p.heroDone and not p.doubleDone and now - p.at > 0.5)
    or dist(hp, p.hero) > Spec.FIELD_RADIUS or dist(hp, p.double) > Spec.FIELD_RADIUS then
    G.pair = nil
  end
end

function ClosePair.pairHalf(isHero)
  local p = G.pair
  if p == nil then return nil end
  if isHero then return (not p.heroDone) and p.hero or nil end
  return (not p.doubleDone) and p.double or nil
end

function ClosePair.castHalf(u, s, isHero, now)
  local c = ClosePair.pairHalf(isHero)
  local mf = c and ClosePair.fieldReady(u, s, now)
  if not mf then return false end
  local label = G.pair.close and "magnetic field (close pair)" or "magnetic field (pair)"
  if not send(u, s, mf, label, nil, c, now) then return false end
  if isHero then G.pair.heroDone = true else G.pair.doubleDone = true end
  G.lastFieldAt = now
  local f = addField(c, now, mf)
  if G.pair.close then
    if isHero then
      G.pair.first=f
    else
      G.pair.second=f
      G.closeZone=G.pair
    end
  end
  s.pending.field, s.pending.half, s.pending.pair = f, isHero and "hero" or "double", G.pair
  return true
end

function ClosePair.range(u, mf)
  local r = tonumber(Try(Ability.GetCastRange,mf)) or 0
  return (r > 0 and r or 900) + castBonus(u)
end

function ClosePair.plan(me,dbl,hp,dp,mf,df,enemies,setting,rescue)
  if not enemies or #enemies==0 then return end
  local radius, nearest, want = Spec.FIELD_RADIUS, math.huge, 0
  local margin = math.max(0,math.min(50,math.floor(setting)))
  local auto = margin == 0
  if auto then margin = 50 end
  for _,enemy in ipairs(enemies) do
    local dx,dy = enemy.p.x-hp.x,enemy.p.y-hp.y
    local d2 = dx*dx+dy*dy
    if d2 < nearest then
      nearest = d2
      if d2 > 0 then want = atan2(dy,dx) end
    end
    if auto then

      local sep = math.min(radius-1,math.max(0,hulls(me,enemy.unit)-1))
      margin = math.min(margin,math.max(1,math.floor(radius-math.sqrt(radius*radius-sep*sep))))
    end
  end
  if not rescue and nearest > fieldTrigger()^2 then return end
  local offset = radius-margin
  local hr, dr = ClosePair.range(me,mf),ClosePair.range(dbl,df)
  if hr < offset then return end
  local dx,dy = dp.x-hp.x,dp.y-hp.y
  local dd = math.sqrt(dx*dx+dy*dy)
  if dd > dr+offset then return end

  local bestHits,bestClear,bestD = math.huge,-math.huge,math.huge
  local bx,by
  for k=0,36 do
    local angle = k==36 and atan2(dy,dx) or want + k*math.pi/36
    local x,y = math.cos(angle)*offset,math.sin(angle)*offset
    if dx*x+dy*y<0 then x,y=-x,-y end
    local d2 = (dx-x)^2 + (dy-y)^2
    if d2 <= dr*dr + 0.001 then
      local hits,clear = 0,math.huge
      for _,enemy in ipairs(enemies) do
        local ex,ey = enemy.p.x-hp.x,enemy.p.y-hp.y
        local gap = ex*ex+ey*ey+offset*offset+2*math.abs(ex*x+ey*y)-radius*radius
        if gap<=0 then hits=hits+1 end
        clear=math.min(clear,gap)
      end
      if hits<bestHits or (hits==bestHits and (clear>bestClear+0.001 or
        (math.abs(clear-bestClear)<=0.001 and d2<bestD))) then
        bestHits,bestClear,bestD,bx,by=hits,clear,d2,x,y
      end
    end
  end
  if not bx then return end
  return Vector(hp.x-bx,hp.y-by,hp.z),Vector(hp.x+bx,hp.y+by,hp.z),margin
end

function ClosePair.waitManta(s,now)
  return (s.pending and s.pending.key=="item_manta") or (s.mantaUntil and now<=s.mantaUntil)
end

function ClosePair.prepareManta(me,hs,mf,now)
  if not on(ui.mantaH) or not Plan.allows(Plan.main,"item_manta") then return false end
  local m=item(me,"item_manta")
  if not m then return false end
  if (Try(Ability.GetCooldown,m) or 0)>0 then
    local elapsed=Try(Ability.SecondsSinceLastUse,m)
    if type(elapsed)=="number" and elapsed>=0 then
      local remaining=OrderControl.mantaDuration(m)-elapsed
      if remaining>0 then
        hs.mantaUntil=now+remaining
        return true
      end
    end
    return false
  end
  local mana=Try(NPC.GetMana,me)
  local cost=(Try(Ability.GetManaCost,m) or 0)+(Try(Ability.GetManaCost,mf) or 0)
  if mana and mana<cost then
    if on(ui.debug) then Note("close fields: skipped Manta, mana %.0f/%.0f",mana,cost) end
    return false
  end
  if not castable(me,m) then return false end
  if now<(hs.backoff.item_manta or 0) or inFlight(hs,"item_manta") then return true end
  if not send(me,hs,m,"item_manta (before close fields)",nil,nil,now) then
    hs.backoff.item_manta=now+0.2
  end
  return true
end

function ClosePair.start(me,dbl,now)
  if not G.closeEnemies or #G.closeEnemies==0 or G.pair or not G.heroIn
    or not alive(me) or not alive(dbl) or now-D.playerAt<0.45 then return false end
  local hp,dp = pos(me),pos(dbl)
  if not hp or not dp or G.closeZone or fieldOn(me) then return false end
  local hs,ds = unitState(me),unitState(dbl)
  if not ready(me,hs,now) or not ready(dbl,ds,now) then return false end
  local mf,df = ClosePair.fieldReady(me,hs,now),ClosePair.fieldReady(dbl,ds,now)
  if not mf or not df then return false end
  local a,b,margin = ClosePair.plan(me,dbl,hp,dp,mf,df,G.closeEnemies,num(ui.pairMargin,0))
  if not a then return false end
  if ClosePair.prepareManta(me,hs,mf,now) then return true end
  G.pair = {hero=a,double=b,heroDone=false,doubleDone=false,at=now,
            close=true,main=me,actor=dbl,birth=D.bornAt,margin=margin,center=hp}
  if not ClosePair.castHalf(me,hs,true,now) then G.pair=nil return false end
  if on(ui.debug) then
    Note("close fields: margin=%d separation=%d threats=%d",margin,2*(Spec.FIELD_RADIUS-margin),#G.closeEnemies)
  end
  return true
end

function ClosePair.waitForSpawn(me,now)
  if not G.summon or now-G.summon.at>=0.6 or G.closeZone or G.pair or fieldOn(me) then return false end
  return ClosePair.fieldReady(me,unitState(me),now) and true or false
end

function ClosePair.diagnose(me,dbl,now,fight,spawning,leased)
  if not G.heroIn or not on(ui.closePair) then return end
  local why
  if not on(ui.cField) then why="combo W disabled"
  elseif G.omniReserve then why="Omnislash reserve"
  elseif G.blockFields then why="Duel reserve"
  elseif not fight then why="no active target"
  elseif ClosePair.waitManta(unitState(me),now) then why="waiting for Manta and new position"
  elseif G.closeZone then why=G.closeZone.locked and "active" or "pending confirmation"
  elseif G.pair and G.pair.close then why="waiting for second W"
  elseif not G.closeEnemies or #G.closeEnemies==0 then why="no visible enemy within "..fieldTrigger()
  elseif spawning then why="waiting for new Double"
  elseif not dbl then why="no Double"
  elseif leased then why="Double on rescue"
  elseif now-D.playerAt<0.45 then why="recent manual order"
  elseif fieldOn(me) then why="inside existing field"
  elseif not ClosePair.fieldReady(me,unitState(me),now) then why="main W unavailable"
  elseif not ClosePair.fieldReady(dbl,unitState(dbl),now) then why="Double W unavailable"
  elseif not canAct(me) or not canAct(dbl) then why="controlled or channeling"
  elseif not pos(dbl) or not pos(me) or dist(pos(me),pos(dbl))>ClosePair.range(dbl,Try(NPC.GetAbility,dbl,Spec.FIELD))+Spec.FIELD_RADIUS then why="Double out of range"
  else why="waiting for combo orders" end
  if G.fieldWhy==why and G.fieldRun==G.startAt then return end
  G.fieldWhy,G.fieldRun=why,G.startAt
  local function details(u)
    if not u then return "-" end
    local w=Try(NPC.GetAbility,u,Spec.FIELD)
    if not w then return "no W" end
    return string.format("lvl=%s mana=%.0f/%.0f cd=%.2f silence=%s",Journal.value(Try(Ability.GetLevel,w)),
      Try(NPC.GetMana,u) or -1,Try(Ability.GetManaCost,w) or -1,Try(Ability.GetCooldown,w) or -1,
      tostring(hasState(u,MS().MODIFIER_STATE_SILENCED)))
  end
  Note("close fields: %s; main [%s] double [%s] t=%.2f",why,details(me),details(dbl),Journal.comboTime(now))
end

function ClosePair.finish(dbl,s,now)
  local p=G.pair
  if not p or not p.close or p.doubleDone or not p.heroDone then return false end
  local hp,dp=pos(p.main),pos(dbl)
  local mf=ClosePair.fieldReady(dbl,s,now)
  if not hp or not dp or not mf or not G.closeEnemies or #G.closeEnemies==0
    or not alive(p.main) or p.actor~=dbl or p.birth~=D.bornAt or now-p.at>0.5
    or dist(hp,p.hero)>=Spec.FIELD_RADIUS or dist(hp,p.double)>=Spec.FIELD_RADIUS
    or dist(dp,p.double)>ClosePair.range(dbl,mf)+0.001 then
    G.pair=nil
    return false
  end
  return ClosePair.castHalf(dbl,s,false,now)
end

function ClosePair.track(me,s,h,now)
  local z=G.closeZone
  if not z then return end
  local a,b=z.first,z.second
  local up,tp=pos(me),h and pos(h)
  if not G.closeEnemies or z.main~=me or not alive(me) or not up or not tp
    or now>=a.at+a.lasts or now>=b.at+b.lasts
    or (now-z.at>1.5 and not (a.confirmed and b.confirmed)) then
    G.closeZone=nil
    return
  end
  local reach=attackRange(me)+hulls(me,h)
  local outside=dist(up,z.hero)>=Spec.FIELD_RADIUS or dist(up,z.double)>=Spec.FIELD_RADIUS
  if dist(up,tp)>reach or (outside and (dist(z.center,tp)>reach or dist(up,z.center)>90)) then
    G.closeZone=nil
    s.attackSentAt=nil
    return
  end
  if not a.confirmed or not b.confirmed or now<a.at or now<b.at then return end
  z.locked=true
end

function ClosePair.stay(u,s,up,now)
  local z=G.closeZone
  if not z or not z.locked or z.main~=u or hasState(u,MS().MODIFIER_STATE_ROOTED) then return false end
  local off=dist(up,z.hero)>=Spec.FIELD_RADIUS or dist(up,z.double)>=Spec.FIELD_RADIUS
  if not off and (Try(NPC.IsRunning,u)~=true or Try(NPC.IsAttacking,u)==true) then return false end
  local kind=off and ORDER.move or ORDER.hold
  if z.lastKind==kind and now-z.lastAt<0.18 then return true end
  local sent=direct(u,kind,nil,z.center,nil)
  if not sent then
    if off then sent=OrderControl.orderCall(u,NPC.MoveTo,u,z.center,false,false,false,false,"arcw_lua")
    else
      local player=Try(Players.GetLocal)
      sent=player and OrderControl.orderCall(u,Player.HoldPosition,player,u,false,false,false,"arcw_lua")
    end
  end
  if not sent then return false end
  z.lastAt,z.lastKind=now,kind
  s.attackSentAt,s.nextOrder=nil,now
  return true
end

function ClosePair.castField(u, s, p, label, now)
  local mf = ClosePair.fieldReady(u, s, now)
  if not mf then return false end

  for _,f in ipairs(G.fields) do
    if dist(f.pos,p) <= 90 and now < f.at + f.lasts - 0.35 then return false end
  end
  if not send(u, s, mf, label, nil, p, now) then return false end
  G.lastFieldAt = now
  local f = addField(p, now, mf)
  s.pending.field = f
  return true
end

local function needsMana(u, gain)
  if hasState(u, MS().MODIFIER_STATE_SILENCED) then return false end
  local mana = Try(NPC.GetMana, u) or 0
  for _, n in ipairs(Perf.lists.spells) do
    local ab = Try(NPC.GetAbility, u, n)
    local cost = ab and Try(Ability.GetManaCost, ab) or 0
    if ab and (Try(Ability.GetLevel, ab) or 0) > 0 and (Try(Ability.GetCooldown, ab) or 1) <= 0
      and cost > mana and cost - mana <= gain then
      return true
    end
  end
  return false
end

Aid.charged={item_magic_stick=true,item_magic_wand=true,item_holy_locket=true}
Aid.team={item_mekansm="mek",item_guardian_greaves="mek",item_pipe="pipe",item_crimson_guard="crimson",item_ash_legion_shield="ash"}
Aid.active={
  item_minotaur_horn="modifier_black_king_bar_immune",item_black_king_bar="modifier_black_king_bar_immune",
  item_glimmer_cape="modifier_item_glimmer_cape_fade",item_lotus_orb="modifier_item_lotus_orb_active",
  item_solar_crest="modifier_item_solar_crest_armor_addition",item_pavise="modifier_item_pavise_shield",
  item_blade_mail="modifier_item_blade_mail_reflect",item_pipe="modifier_item_pipe_barrier",
  item_crimson_guard="modifier_item_crimson_guard_extra",item_ash_legion_shield="modifier_item_ash_legion_shield",
  item_polliwog_charm="modifier_item_polliwog_charm_buff",item_seeds_of_serenity="modifier_item_seeds_of_serenity_active",
  item_satanic="modifier_item_satanic_unholy"
}
Aid.healing={item_cheese=true,item_faerie_fire=true,item_magic_stick=true,item_magic_wand=true,item_holy_locket=true,
  item_guardian_greaves=true,item_mekansm=true}
function Aid.satanic(u,s,now,plan)
  if has(u,"modifier_item_satanic_unholy") or inFlight(s,"item_satanic") then return true end
  if not plan or not plan.rank or not plan.rank.item_satanic then return false end
  local it=item(u,"item_satanic")
  return it and (Try(Ability.GetCooldown,it) or 0)<=0 and usable(u,s,it,now)
end
function Aid.allowed(u,s,key,it,now,plan,full)
  if full and Aid.healing[key] then return false end
  if Aid.charged[key] and (Try(Item.GetCurrentCharges,it) or 0)<=0 then return false end
  if Aid.active[key] and has(u,Aid.active[key]) then return false end
  local family=Aid.team[key]
  if family then
    if (family=="mek" and has(u,"modifier_item_mekansm_noheal")) or
      (family=="pipe" and has(u,"modifier_item_pipe_debuff")) or
      (family=="crimson" and has(u,"modifier_item_crimson_guard_nostack")) then return false end
    local last=G.aidTeam and G.aidTeam[family]
    if last and last.actor~=u and now-last.at<0.45 and not last.failed then
      local a,b=pos(u),pos(last.actor)
      if a and b and dist(a,b)<=last.radius then return false end
    end
  end
  if key=="item_ethereal_blade" or key=="item_ghost" or key=="item_crellas_crozier" then
    if has(u,"modifier_ghost_state") or has(u,Spec.ETHEREAL_MOD) or has(u,"modifier_item_crellas_crozier_active")
      or has(u,"modifier_black_king_bar_immune") or Aid.satanic(u,s,now,plan) then return false end
  end
  if (key=="item_cyclone" or key=="item_wind_waker") and has(u,"modifier_item_satanic_unholy") then return false end
  if key=="item_manta" and (G.closeZone or G.pair or G.omniHold) then return false end
  return true
end

function Aid.cast(u,s,plan,now,hp,maxHp,damage)
  local owns=Plan.owned(u)
  for _,key in ipairs(plan.order) do
    local it=(not owns or owns[key]) and item(u,key)
    if it and now-(s.castAt[key] or -100)>0.8 and usable(u,s,it,now)
      and Aid.allowed(u,s,key,it,now,plan,hp>=maxHp) then
      if send(u,s,it,key.." (HP save)",u,pos(u),now) then
        local r={at=now,actor=u,hp=hp,damage=damage,cast=s.pending}
        s.aid=r
        local family=Aid.team[key]
        if family then
          G.aidTeam=G.aidTeam or {}
          r.radius=Forecast.value(it,{"radius","barrier_radius","block_radius","heal_radius"},1200)
          G.aidTeam[family]=r
        end
        r.cast.freeAt=nil
        r.cast.onRefuse=function() r.failed=true end
        if on(ui.debug) then Note("save actor=%s item=%s hp=%d/%d predicted=%.0f",Journal.role(u),Journal.action(key),hp,maxHp,hp-damage) end
        return true
      end
    end
  end
  return false
end

function Aid.check(u,s,plan,slider,now)
  if not alive(u) then s.hits,s.aid,s.aidHp=nil,nil,nil return end
  if s.aid and not s.aid.cast.confirmed and not s.aid.failed then pendingBusy(s,now) end
  local hp=Try(Entity.GetHealth,u)
  local maxHp=Try(Entity.GetMaxHealth,u)
  if not hp or not maxHp or maxHp<=0 or hp<=0 then return end
  local damage=Aid.incoming(u,s,now)
  local threshold=math.max(1,math.min(99,num(slider,30)))
  local falling=s.aidHp and hp<s.aidHp
  s.aidHp=hp
  local last=s.aid
  if hp*100>threshold*maxHp and (hp-damage)*100>threshold*maxHp then
    if last and (last.failed or last.cast.confirmed and now-last.at>=0.35) then s.aid=nil end
    return
  end
  if last and not last.failed then
    if falling then
      if last.damage>0 and now-last.at<=0.5 then last.damage=0
      else last.fell=true end
    end
    if not last.cast.confirmed or now-last.at<0.35 or not last.fell and damage<=0 then return end
  end
  if not plan.order or #plan.order==0 or not targetable(u) or not ready(u,s,now) then return end
  if hasState(u,MS().MODIFIER_STATE_MUTED) or has(u,"modifier_item_aeon_disk_buff") then return end
  Aid.cast(u,s,plan,now,hp,maxHp,damage)
end

function Aid.update(me,hs,dbl,now,spawning)
  local main=on(ui.aidH) and Plan.aidH.widget and me or nil
  local clone=on(ui.aidD) and Plan.aidD.widget and not spawning and dbl or nil
  if G.aidMain~=main then hs.hits,hs.aid,hs.aidHp=nil,nil,nil end
  if clone and G.aidDouble~=clone then
    local ds=unitState(clone)
    ds.hits,ds.aid,ds.aidHp=nil,nil,nil
  end
  G.aidMain,G.aidDouble=main,clone
  if not main and not clone then return end
  if now>=(G.aidReadAt or -100) then
    G.aidReadAt=now+0.35
    if not Plan.aidH.widget or not Plan.aidH.widget.SetCallback then Plan.read(Plan.aidH) end
    if not Plan.aidD.widget or not Plan.aidD.widget.SetCallback then Plan.read(Plan.aidD) end
  end
  if main then Aid.check(me,hs,Plan.aidH,ui.aidHpH,now) end
  if clone then Aid.check(clone,unitState(clone),Plan.aidD,ui.aidHpD,now) end
end

local function manaBoots(u,s,now)
  local boots=useItem(u,s,"item_arcane_boots",now,3)
  if boots and needsMana(u,150) then return send(u,s,boots,"item_arcane_boots",nil,nil,now) end
  return false
end

local function fightState(h, now)

  if not G.frame or G.fightEpoch ~= Perf.epoch or G.fightTime ~= now then
    for id, q in pairs(G.fights) do
      if now < q.at or now - q.at > 15 or not alive(q.target) then G.fights[id] = nil end
    end
    G.fightEpoch, G.fightTime = Perf.epoch, now
  end
  local id = idx(h)
  local q = G.fights[id]
  if q == nil or q.target ~= h then
    q = { target = h, lastHoldAt = -100, lastSilenceAt = -100, linkenPopUntil = -100 }
    G.fights[id] = q
  end
  q.at = now
  return q
end

local Effects = {
  groups = {
    item_orchid="silence", item_bloodthorn="silence",
    item_rod_of_atos="root", item_gungir="root",
    item_diffusal_blade="purge", item_disperser="purge",
    item_spirit_vessel="soul", item_urn_of_shadows="soul",
    item_veil_of_discord="amp", item_jidi_pollen_bag="amp"
  },
  specs = {

    arc_warden_flux={0.38,6,"modifier_arc_warden_flux","modifier_arc_warden_flux_debuff"},
    item_nullifier={0.30,5,"modifier_item_nullifier_mute","modifier_item_nullifier_slow","modifier_item_nullifier_debuff"},
    silence={0.01,5,"modifier_orchid_malevolence_debuff","modifier_bloodthorn_debuff","modifier_item_bloodthorn_debuff"},
    root={0.30,2,"modifier_rod_of_atos_debuff","modifier_gungnir_debuff","modifier_item_gleipnir_root"},
    item_sheepstick={0.01,2.8,"modifier_sheepstick_debuff"},
    item_abyssal_blade={0.12,1.6,"modifier_bashed","modifier_abyssal_blade_stun"},
    purge={0.15,4,"modifier_item_diffusal_blade_slow","modifier_item_disperser_slow","modifier_item_diffusal_blade_purge"},
    soul={0.15,8,"modifier_item_spirit_vessel_damage","modifier_item_urn_damage"},
    item_heavens_halberd={0.15,3,"modifier_heavens_halberd_debuff","modifier_item_heavens_halberd_debuff"},
    item_medallion_of_courage={0.15,7,"modifier_item_medallion_of_courage_armor_reduction"},
    item_crippling_crossbow={0.15,2,"modifier_item_crippling_crossbow_debuff"},
    item_essence_distiller={0.15,2,"modifier_item_essence_distiller_debuff"},
    amp={0.20,6,"modifier_item_veil_of_discord_debuff","modifier_item_jidi_pollen_bag_debuff"},
    item_ethereal_blade={0.20,3,Spec.ETHEREAL_MOD},
    item_shivas_guard={0.20,4,"modifier_item_shivas_guard_blast","modifier_item_shivas_guard_debuff"},
    item_blood_grenade={0.25,5,"modifier_item_blood_grenade"},
    arc_warden_spark_wraith={0,Spec.SPARK_ARM,"modifier_arc_warden_spark_wraith_purge"},
    item_harpoon={0,0.85,"modifier_item_harpoon_pull"},
    dagon={0,0.35}
  }
}
function Effects.group(key)
  if key:find("^item_dagon") then return "dagon" end
  return Effects.groups[key] or key
end
function Effects.track(s, h, key, now)
  local group = Effects.group(key)
  local spec = Effects.specs[group]
  if not spec then return end
  local q, p = fightState(h,now), s.pending
  q.effects = q.effects or {}
  local duration = spec[2]
  if group=="arc_warden_spark_wraith" then
    duration=Forecast.activation(p.ab)
  elseif group~="dagon" and group~="item_harpoon" then
    local v=tonumber(Try(Ability.GetLevelSpecialValueFor,p.ab,"duration"))
    if v and v>0 and v<=15 then duration=v end
  end
  q.effects[group] = {cast=p, state=s, duration=duration, origin=Forecast.speeds[key] and pos(p.actor) or nil}
end
function Effects.blocked(h, key, now, casterState)
  local group = Effects.group(key)
  local spec = Effects.specs[group]
  if not spec then return false end
  local q = fightState(h, now)
  local r = q.effects and q.effects[group]
  if r and not r.cast.confirmed then
    local p = r.cast
    if U[idx(p.actor)] == r.state then pendingBusy(r.state, now) end
    if not p.confirmed then
      if U[idx(p.actor)] == r.state and inFlight(r.state,p.key) then return true end
      q.effects[group], r = nil, nil
    end
  end
  local expires, active = 0, false

  if r and type(NPC.GetModifiers) == "function" and Modifier and Modifier.GetAbility and Modifier.IsDebuff then
    if q.modsAt ~= now then
      q.modsAt, q.timed = now, {}
      for _,mod in ipairs(Try(NPC.GetModifiers,h) or Perf.empty) do
        if Try(Modifier.IsDebuff,mod) == true then
          local ab = Try(Modifier.GetAbility,mod)
          local n = ab and Try(Ability.GetName,ab)
          local die = Try(Modifier.GetDieTime,mod)
          if type(n) == "string" and type(die) == "number" and die > now then
            local id = Effects.group(n)
            q.timed[id] = math.max(q.timed[id] or 0,die)
          end
        end
      end
    end
    if q.timed[group] then expires, active = q.timed[group], true end
  end
  for i=3,#spec do
    local mod = Try(NPC.GetModifier, h, spec[i])
    if mod or has(h,spec[i]) then
      active = true
      local die = mod and Try(Modifier.GetDieTime,mod)
      if type(die) == "number" and die > 0 then expires = math.max(expires,die)
      else expires = math.huge end
    end
  end
  local cutoff = now + spec[1]
  local control = group=="item_sheepstick" or group=="silence"
  if control and casterState and expires > cutoff and expires < cutoff + math.max(OrderControl.speculative,OrderControl.orderGap(casterState)) then
    casterState.renewAt=now
  end
  if r then
    local elapsed = now - r.cast.confirmedAt

    if active and (expires > cutoff or (control and elapsed >= 0.35 and expires > now)) then r.observed = true end
    if elapsed < math.min(0.35,r.duration) then return true end
    if not r.observed and r.cast.confirmedAt + r.duration > cutoff then return true end
    if not active or expires <= cutoff then q.effects[group] = nil end
  end
  return active and expires > cutoff
end

function Effects.observe(h,now)
  local q = G.fights and G.fights[idx(h)]
  if not q or q.target ~= h or not q.effects or q.sampleAt == now then return end
  q.sampleAt = now
  for group,r in pairs(q.effects) do
    if r.cast.confirmed then Effects.blocked(h,group,now) end
  end
end
function Effects.cast(u,s,h,now,ab,label,target,point,after)
  local key = Try(Ability.GetName,ab) or label
  if Effects.blocked(h,key,now,s) or not send(u,s,ab,label,target,point,now,after) then return false end
  Effects.track(s,h,key,now)
  return true
end

do
  local spells={
    abaddon_aphotic_shield=true,antimage_counterspell=true,dark_seer_surge=true,
    ember_spirit_flame_guard=true,legion_commander_press_the_attack=true,
    lich_frost_shield=true,lich_frost_armor=true,necrolyte_ghost_shroud=true,
    ogre_magi_frost_armor=true,omniknight_repel=true,omniknight_martyr=true,
    oracle_fates_edict=true,pangolier_shield_crash=true,pugna_decrepify=true,
    slardar_sprint=true,spirit_breaker_bulldoze=true,sven_warcry=true,
    techies_reactive_tazer=true,tinker_defense_matrix=true,treant_living_armor=true,
    void_spirit_resonant_pulse=true,windrunner_windrun=true,
    warlock_shadow_word=true,oracle_purifying_flames=true,huskar_inner_vitality=true
  }
  local items={"item_ghost","item_glimmer_cape","item_cyclone","item_wind_waker",
    "item_ethereal_blade","item_pavise","item_solar_crest","item_crimson_guard",
    "item_pipe","item_disperser","item_crellas_crozier","item_shadow_amulet",
    "item_metamorphic_mandible","item_idol_of_screeauk","item_mjollnir"}
  local buffs={
    modifier_ghost_state="item_ghost",modifier_item_glimmer_cape_fade="item_glimmer_cape",
    modifier_item_crellas_crozier_active="item_crellas_crozier",modifier_item_pavise_shield="item_pavise",
    modifier_item_solar_crest_armor_addition="item_solar_crest",modifier_item_pipe_barrier="item_pipe",
    modifier_item_crimson_guard_extra="item_crimson_guard",modifier_item_aeon_disk_buff="item_aeon_disk",
    modifier_item_mjollnir_static="item_mjollnir",modifier_item_shadow_amulet_fade="item_shadow_amulet",
    modifier_item_disperser_movespeed_buff="item_disperser",modifier_necrolyte_ghost_shroud_active="necrolyte_ghost_shroud",
    modifier_pangolier_shield_crash_buff="pangolier_shield_crash",
    modifier_void_spirit_resonant_pulse_physical_buff="void_spirit_resonant_pulse"
  }
  for name in pairs(spells) do buffs["modifier_"..name]=name end
  local function purgeable(h,ab,key)
    if key=="windrunner_windrun" then
      local talent=Try(NPC.GetAbility,h,"special_bonus_unique_windranger_windrun_undispellable")
      if talent and (Try(Ability.GetLevel,talent) or 0)>0 then return false end
    end
    if not ab then return true end
    if (Try(Ability.GetLevelSpecialValueFor,ab,"cannot_be_dispelled") or 0)>0 then return false end
    local kind=Try(Ability.GetDispellableType,ab)
    local types=Enum.DispellableTypes
    return kind==nil or kind==(types and types.SPELL_DISPELLABLE_YES or 2)
  end
  local function available(h,ab,key,spell,mana)
    if not ab or Try(Ability.IsHidden,ab)==true or Try(Ability.IsActivated,ab)==false
      or Try(Ability.IsPassive,ab)==true or (spell and (Try(Ability.GetLevel,ab) or 0)<1)
      or not purgeable(h,ab,key) then return false end
    if Try(Ability.IsInAbilityPhase,ab)==true then return true end
    return (Try(Ability.GetCooldown,ab) or 0)<=0 and (Try(Ability.GetManaCost,ab) or 0)<=mana
      and Try(Ability.IsCastable,ab,mana)==true
  end
  local fixedModes={[1]=true,[2]=true,[3]=true,[4]=true,[5]=true,[16]=true,[22]=true,[23]=true}
  local function defenses(h,q)
    local name=Try(NPC.GetUnitName,h)
    if not name or name=="npc_dota_hero_rubick" or name=="npc_dota_hero_morphling" then return end
    if q.defenseHero==name then return q.defenseNames end
    if not NPC.GetAbility or not fixedModes[Try(GameRules.GetGameMode)] then return end
    local owner=name:match("^npc_dota_hero_(.+)$")
    if not owner then return end
    local names={}
    for key in pairs(spells) do
      if key:sub(1,#owner+1)==owner.."_" then names[#names+1]=key end
    end
    if NPC.GetAbilityByIndex then
      for i=0,15 do
        local ab=Try(NPC.GetAbilityByIndex,h,i)
        if ab then
          local key=Try(Ability.GetName,ab)
          if not key or spells[key] and (key:sub(1,#owner+1)~=owner.."_" or not Try(NPC.GetAbility,h,key)) then return end
        end
      end
    end
    q.defenseHero,q.defenseNames=name,names
    return names
  end

  local function defenseKey(h,now,q)
    local mods=Try(NPC.GetModifiers,h)
    if type(mods)=="table" then
      for _,m in ipairs(mods) do
        local name=Try(Modifier.GetName,m)
        local key=buffs[name]
        if key and Try(Modifier.IsDebuff,m)~=true then
          local ab=Try(Modifier.GetAbility,m)
          local endAt=Try(Modifier.GetDieTime,m) or 0
          if (endAt<=0 or endAt>now) and (key=="item_aeon_disk" or purgeable(h,ab,key)) then return key end
        end
      end
    else
      for name,key in pairs(buffs) do
        if has(h,name) and purgeable(h,Try(NPC.GetAbility,h,key),key) then return key end
      end
    end
    if not canAct(h) then return end
    local mana=Try(NPC.GetMana,h) or 0
    if not hasState(h,MS().MODIFIER_STATE_SILENCED) then
      local names=defenses(h,q)
      if names then
        for _,key in ipairs(names) do
          if available(h,Try(NPC.GetAbility,h,key),key,true,mana) then return key end
        end
      elseif NPC.GetAbilityByIndex then
        for i=0,15 do
          local ab=Try(NPC.GetAbilityByIndex,h,i)
          local key=ab and Try(Ability.GetName,ab)
          if spells[key] and available(h,ab,key,true,mana) then return key end
        end
      else
        for key in pairs(spells) do
          if available(h,Try(NPC.GetAbility,h,key),key,true,mana) then return key end
        end
      end
    end
    if not hasState(h,MS().MODIFIER_STATE_MUTED) then
      local bag=Perf.enemyBag
      local keys=Perf.inventory(h,bag)
      for _,key in ipairs(items) do
        if (not keys or keys[key]) and available(h,Try(Perf.lookup,h,bag,key),key,false,mana) then return key end
      end
    end
  end
  function Effects.nullify(u,s,h,now,d)
    local key="item_nullifier"
    local it=useItem(u,s,key,now)
    if not it or d>Entry.range(u,it,key) or Effects.blocked(h,key,now) then return false end
    local q=fightState(h,now)
    if q.purgeAt~=now then q.purgeAt,q.purgeKey=now,defenseKey(h,now,q) end
    if not q.purgeKey then return false end
    return Effects.cast(u,s,h,now,it,"item_nullifier ("..q.purgeKey..")",h,nil)
  end
end


local function burst(u, s, h, now, d, ar, z, f, only)
  local up, tp = pos(u), pos(h)
  local rooted = hasState(u, MS().MODIFIER_STATE_ROOTED)
  local bonus = castBonus(u)
  if f.aimed then
    for _, it_ in ipairs(Spec.DEBUFFS) do
      local it = (not only or only==it_[1]) and useItem(u, s, it_[1], now)
      if it and (not f.linken or it_.soul) and not Effects.blocked(h,it_[1],now) and d < it_[2] + bonus + 100
        and not (it_.soul and (Try(Item.GetCurrentCharges, it) or 0) <= 0)
        and not (it_[1] == "item_heavens_halberd" and has(h, "modifier_axe_berserkers_call")) then
        return Effects.cast(u,s,h,now,it,it_[1],h,nil)
      end
    end
  end
  if f.spellOk then
    for _, it_ in ipairs(Spec.AMPS) do
      local it = (not only or only==it_[1]) and useItem(u, s, it_[1], now)
      if it and d <= it_[2] and not Effects.blocked(h,it_[1],now) then return Effects.cast(u,s,h,now,it,it_[1],nil,tp) end
    end
  end

  local ranks=Plan.current and Plan.current.rank
  local beforeDagon=ranks and ranks.item_ethereal_blade and ranks.item_dagon and ranks.item_ethereal_blade<ranks.item_dagon
  if (not only or only=="item_ethereal_blade") and f.aimed and not f.linken and beforeDagon and not has(u,"modifier_item_satanic_unholy") and not Effects.blocked(h,"item_ethereal_blade",now) then
    local eb = useItem(u, s, "item_ethereal_blade", now)
    if eb and d < math.max(800, Try(Ability.GetCastRange, eb) or 0) + bonus then
      local dagon = false
      for _, it_ in ipairs(Spec.NUKES) do
        if it_[3] and useItem(u, s, it_[1], now) then dagon = true break end
      end

      if dagon and Effects.cast(u,s,h,now,eb,"item_ethereal_blade (target)",h,nil) then
        G.etherealOn, G.etherealLandAt = idx(h), now + Spec.LATENCY + 0.1 + d / Spec.ETHEREAL_SPEED
        return true
      end
    end
  end

  local bladeFlying = G.etherealOn == idx(h) and now < (G.etherealLandAt or -100) and not has(h, Spec.ETHEREAL_MOD)
  if f.spellOk and not f.linken then
    for _, it_ in ipairs(Spec.NUKES) do
      local targeted = it_[3] == true
      local it = (not only or only==Plan.key(it_[1])) and not (targeted and bladeFlying) and useItem(u, s, it_[1], now, it_[1] == "item_blood_grenade" and 3 or 0.8)
      if it and (not targeted or f.aimed) and not Effects.blocked(h,it_[1],now) then
        local range = targeted and math.max(it_[2], Try(Ability.GetCastRange, it) or 0) + bonus + 300 or it_[2]
        if d < range then return Effects.cast(u,s,h,now,it,it_[1],targeted and h or nil,tp) end
      end
    end
  end
  local hitting = d < ar + 150
  local chase = f.seen and d > f.reach + 25 and d < f.reach + 450
  local chaseFar = not rooted and f.seen and d > f.reach + 25 and d < f.reach + 600
  local rule = {
    manta = hitting and has(u,Spec.DOUBLE_MOD),
    hitting = hitting, chase = chase, focused = z.focused,
    kobold = chaseFar and not has(u, "modifier_item_kobold_cup"),
    spider = chaseFar and not has(u, "modifier_item_spider_legs_active"),
    demonicon = d < ar + 300 and now - (s.castAt["item_demonicon"] or -100) >= 65,
  }
  for _, b in ipairs(Spec.BUFFS) do
    if (not only or only==b[1]) and rule[b[2]] and not (b[1]=="item_mjollnir" and on(ui.autoSphere) and has(u,Spec.DOUBLE_MOD)) then
      local it = useItem(u, s, b[1], now)
      if it then return send(u, s, it, b[1], b.self and u or nil, b.here and up or nil, now) end
    end
  end
  return false
end

Spec.SNEAK_MODS = { "modifier_item_silver_edge_windwalk", "modifier_item_invisibility_edge_windwalk" }
local function sneakMod(u)
  for i,m in ipairs(Spec.SNEAK_MODS) do
    if has(u,m) then return m,Perf.lists.windwalk[i] end
  end
  return nil
end
local function sneak(u, s, h, now, d, ar, reach, loss)
  if Plan.noItems==u or loss > 0.2 or hasState(h, MS().MODIFIER_STATE_ATTACK_IMMUNE) or not visible(h) then
    return false
  end
  local m,key=sneakMod(u)
  if m then
    if not Plan.allows(Plan.current,key) then return false end

    if hasState(u, MS().MODIFIER_STATE_DISARMED)
      or (hasState(u, MS().MODIFIER_STATE_ROOTED) and d > reach + 50) then return false end
    local mod = Try(NPC.GetModifier, u, m)
    local age = mod and now - (Try(Modifier.GetCreationTime, mod) or now) or 1
    if not hasState(u, MS().MODIFIER_STATE_INVISIBLE) and age < 0.4 and d <= reach + 50 then return true end
    if s.sneakHitAt == nil or now - s.sneakHitAt > 1.5 then
      local player = Try(Players.GetLocal)
      if not player or not OrderControl.attackOrder(player, u, h) then return true end
      s.sneakHitAt = now
      Note("%s -> hit from invisibility  t=%.2f", has(u, Spec.DOUBLE_MOD) and "double" or "hero", Journal.comboTime(now))
    end
    return true
  end
  s.sneakHitAt = nil

  for _, n in ipairs(Perf.lists.windwalk) do
    if now-(s.castAt[n] or -100)<0.5 and Plan.allows(Plan.current,n) and item(u,n) then return true end
  end
  if d > ar + 1000 or has(h, "modifier_silver_edge_debuff")
    or (hasState(u, MS().MODIFIER_STATE_ROOTED) and d > reach + 50) then return false end
  for _, n in ipairs(Perf.lists.windwalk) do
    local it = useItem(u,s,n,now)
    if it then return send(u, s, it, n, nil, nil, now) end
  end
  return false
end

local function holdFits(hs, immune, lotus, seen)
  if hs.point then return not immune end
  return seen and not lotus and (not immune or hs.pierces)
end

local function openerPending(h, now, slot)
  local q = fightState(h, now)
  slot = slot or "opener"
  local p = q[slot]
  if p == nil then return false end
  if p.context ~= G or p.target ~= h or not alive(h) or not alive(p.actor)
    or (p.doubleBirth ~= nil and p.doubleBirth ~= D.bornAt) then q[slot] = nil return false end
  pendingBusy(p.state, now)
  if p.cast.confirmed or not inFlight(p.state, p.cast.key) then q[slot] = nil return false end
  return true
end

local function fightCast(u, s, h, now, slot, timestamp, settle)
  local q, p = fightState(h, now), s.pending
  local claim = { context = G, target = h, actor = u, state = s, cast = p,
                  doubleBirth = has(u, Spec.DOUBLE_MOD) and D.bornAt or nil }
  q[slot] = claim
  p.onConfirm = function(at)
    if claim.context == G and G.fights[idx(h)] == q and q[slot] == claim
      and (claim.doubleBirth == nil or claim.doubleBirth == D.bornAt) then q[timestamp] = at + (settle or 0) end
  end
end

do
  local HEX, BLOOD, ORCHID = "item_sheepstick", "item_bloodthorn", "item_orchid"
  local cleanse = {
    "item_black_king_bar", "item_lotus_orb", "item_manta", "item_cyclone",
    "item_wind_waker", "item_guardian_greaves", "item_satanic", "item_disperser",
    "item_flicker", "item_minotaur_horn", "item_heavy_blade", "item_aeon_disk",
    "item_force_boots", "item_book_of_shadows", "item_panic_button"
  }

  local dangerByHero = {
    npc_dota_hero_ancient_apparition = { ancient_apparition_ice_blast=2 },
    npc_dota_hero_antimage = { antimage_mana_void=2 },
    npc_dota_hero_bane = { bane_fiends_grip=3 },
    npc_dota_hero_batrider = { batrider_flaming_lasso=3 },
    npc_dota_hero_beastmaster = { beastmaster_primal_roar=3 },
    npc_dota_hero_bex = { bex_engorge=3, bex_howling_mass=3 },
    npc_dota_hero_bloodseeker = { bloodseeker_rupture=2 },
    npc_dota_hero_brewmaster = { brewmaster_primal_split=2 },
    npc_dota_hero_chaos_knight = { chaos_knight_phantasm=1 },
    npc_dota_hero_clinkz = { clinkz_burning_army=1 },
    npc_dota_hero_crystal_maiden = { crystal_maiden_freezing_field=2 },
    npc_dota_hero_dark_seer = { dark_seer_wall_of_replica=2 },
    npc_dota_hero_dark_willow = { dark_willow_terrorize=3 },
    npc_dota_hero_dawnbreaker = { dawnbreaker_solar_guardian=2 },
    npc_dota_hero_death_prophet = { death_prophet_exorcism=1 },
    npc_dota_hero_disruptor = { disruptor_static_storm=3 },
    npc_dota_hero_doom_bringer = { doom_bringer_doom=3 },
    npc_dota_hero_earthshaker = { earthshaker_echo_slam=3 },
    npc_dota_hero_elder_titan = { elder_titan_earth_splitter=2 },
    npc_dota_hero_enigma = { enigma_black_hole=3 },
    npc_dota_hero_faceless_void = { faceless_void_chronosphere=3 },
    npc_dota_hero_furion = { furion_wrath_of_nature=1 },
    npc_dota_hero_grimstroke = { grimstroke_soul_chain=2 },
    npc_dota_hero_gyrocopter = { gyrocopter_call_down=1 },
    npc_dota_hero_hoodwink = { hoodwink_sharpshooter=1 },
    npc_dota_hero_jakiro = { jakiro_macropyre=2 },
    npc_dota_hero_juggernaut = { juggernaut_omni_slash=2 },
    npc_dota_hero_kez = { kez_raptor_dance=2 },
    npc_dota_hero_kunkka = { kunkka_ghostship=2 },
    npc_dota_hero_legion_commander = { legion_commander_duel=3 },
    npc_dota_hero_lich = { lich_chain_frost=2 },
    npc_dota_hero_lina = { lina_laguna_blade=1 },
    npc_dota_hero_lion = { lion_finger_of_death=1 },
    npc_dota_hero_luna = { luna_eclipse=2 },
    npc_dota_hero_magnataur = { magnataur_reverse_polarity=3 },
    npc_dota_hero_marci = { marci_unleash=1 },
    npc_dota_hero_mars = { mars_arena_of_blood=3 },
    npc_dota_hero_medusa = { medusa_stone_gaze=3 },
    npc_dota_hero_monkey_king = { monkey_king_wukongs_command=2 },
    npc_dota_hero_muerta = { muerta_pierce_the_veil=1 },
    npc_dota_hero_naga_siren = { naga_siren_song_of_the_siren=3 },
    npc_dota_hero_necrolyte = { necrolyte_reapers_scythe=2 },
    npc_dota_hero_nevermore = { nevermore_requiem=3 },
    npc_dota_hero_obsidian_destroyer = { obsidian_destroyer_sanity_eclipse=2 },
    npc_dota_hero_pangolier = { pangolier_gyroshell=3 },
    npc_dota_hero_phoenix = { phoenix_supernova=3 },
    npc_dota_hero_primal_beast = { primal_beast_pulverize=3 },
    npc_dota_hero_puck = { puck_dream_coil=3 },
    npc_dota_hero_pudge = { pudge_dismember=3 },
    npc_dota_hero_pugna = { pugna_life_drain=1 },
    npc_dota_hero_queenofpain = { queenofpain_sonic_wave=2 },
    npc_dota_hero_rattletrap = { rattletrap_hookshot=2 },
    npc_dota_hero_razor = { razor_eye_of_the_storm=1 },
    npc_dota_hero_ringmaster = { ringmaster_wheel=3 },
    npc_dota_hero_sand_king = { sandking_epicenter=2 },
    npc_dota_hero_silencer = { silencer_global_silence=3 },
    npc_dota_hero_skywrath_mage = { skywrath_mage_mystic_flare=2 },
    npc_dota_hero_snapfire = { snapfire_mortimer_kisses=2 },
    npc_dota_hero_sniper = { sniper_assassinate=1 },
    npc_dota_hero_spectre = { spectre_haunt=1 },
    npc_dota_hero_spirit_breaker = { spirit_breaker_nether_strike=2 },
    npc_dota_hero_sven = { sven_gods_strength=1 },
    npc_dota_hero_terrorblade = { terrorblade_sunder=1 },
    npc_dota_hero_tidehunter = { tidehunter_ravage=3 },
    npc_dota_hero_treant = { treant_overgrowth=3 },
    npc_dota_hero_troll_warlord = { troll_warlord_battle_trance=1 },
    npc_dota_hero_vengefulspirit = { vengefulspirit_nether_swap=2 },
    npc_dota_hero_venomancer = { venomancer_noxious_plague=1 },
    npc_dota_hero_warlock = { warlock_rain_of_chaos=3 },
    npc_dota_hero_windrunner = { windrunner_focusfire=1 },
    npc_dota_hero_winter_wyvern = { winter_wyvern_winters_curse=3 },
    npc_dota_hero_witch_doctor = { witch_doctor_death_ward=3 },
    npc_dota_hero_zuus = { zuus_thundergods_wrath=1 },
  }
  local priority = {}
  for _, spells in pairs(dangerByHero) do
    for name, rank in pairs(spells) do priority[name] = rank end
  end
  Journal.ultimates=priority
  local function selection(group,title,entries,tip)
    if not group.MultiSelect then return nil end
    local list=Try(group.MultiSelect,group,title,entries,false)
    if not list then return nil end
    if list.ToolTip then Try(list.ToolTip,list,tip) end
    return localization.Unwrap(list)
  end

  function Plan.reserveMenu(panel)
    local spells,items={},{}
    for name in pairs(priority) do
      spells[#spells+1]={name,"panorama/images/spellicons/"..name.."_png.vtex_c",true}
    end
    table.sort(spells,function(a,b) return a[1]<b[1] end)
    for _,name in ipairs({ORCHID,BLOOD,HEX}) do
      items[#items+1]={name,"panorama/images/items/"..name:sub(6).."_png.vtex_c",true}
    end
    Plan.ults=selection(panel,"arcw_spells",spells,"arcw_help_spells")
    Plan.reserve=selection(panel,"arcw_locks",items,"arcw_help_locks")
    if not Plan.ults or not Plan.reserve then Try(panel.Label,panel,"arcw_lists_missing") end
  end

  local function selected(list,key)
    return not list or Try(list.Get,list,key)==true
  end

  local function hasCleanse(enemy)

    for _, name in ipairs(cleanse) do
      if Try(NPC.GetItem,enemy,name,true) then return true end
    end
    return false
  end

  local function checkSpell(enemy,ab,rank,checkReady)
    if not ab or (Try(Ability.GetLevel,ab) or 0)<1 then return nil end
    if Try(Ability.IsUltimate,ab)~=true or not selected(Plan.ults,Try(Ability.GetName,ab)) then return nil end
    if checkReady and (Try(Ability.IsInAbilityPhase,ab)==true
      or Try(NPC.GetChannellingAbility,enemy)==ab) then return rank+3 end
    if Try(Ability.IsHidden,ab)==true or Try(Ability.IsActivated,ab)==false then return nil end
    if not checkReady then return 0 end
    local cd=Try(Ability.GetCooldown,ab)
    if type(cd)~="number" or cd>0 then return 0 end
    local mana=Try(NPC.GetMana,enemy)
    if type(mana)=="number" and (mana<(Try(Ability.GetManaCost,ab) or 0)
      or Try(Ability.IsCastable,ab,mana)==false) then return 0 end
    return rank
  end

  local function assess(enemy,spells,copy,checkReady)
    local best,chosen
    if spells then
      for key,rank in pairs(spells) do
        local score=checkSpell(enemy,Try(NPC.GetAbility,enemy,key),rank,checkReady)
        if score and (not best or score>best) then best,chosen=score,key end
        if best and not checkReady then return true,0,chosen end
      end
    end
    if copy and NPC.GetAbilityByIndex then

      for i=0,9 do
        local ab=Try(NPC.GetAbilityByIndex,enemy,i)
        local key=ab and Try(Ability.GetName,ab)
        local rank=key and priority[key]
        if rank then
          local score=checkSpell(enemy,ab,rank,checkReady)
          if score and (not best or score>best) then best,chosen=score,key end
          if best and not checkReady then return true,0,chosen end
        end
      end
    end
    return best~=nil,best or 0,chosen
  end

  function Effects.lastPosition(enemy,now)
    if visible(enemy) then
      local sample=G.mapPositions and G.mapPositions[idx(enemy)]
      if sample then sample.obsolete=true end
      return pos(enemy),now,true
    end
    if not Hero or not Hero.GetLastMaphackPos then return end
    local id=idx(enemy)
    if id==0 then return end
    local cache=G.mapPositions
    if not cache then cache={} G.mapPositions=cache end
    local r=cache[id]
    if not r or r.unit~=enemy or r.checked>now then
      r={unit=enemy,checked=now-1}
      cache[id]=r
    end
    if r.checked~=now then
      r.checked=now
      local p=Try(Hero.GetLastMaphackPos,enemy)
      r.point=nil
      if p and type(p.x)=="number" and type(p.y)=="number" and math.abs(p.x)<math.huge and math.abs(p.y)<math.huge then
        if p.x~=r.x or p.y~=r.y then r.x,r.y,r.at,r.obsolete=p.x,p.y,now,false end
        r.point=p
      end
    end
    if r.point and not r.obsolete and now-r.at<=6 then return r.point,r.at,false end
  end

  function Effects.watchThreats(me,now,heroKey)
    G.smartOwner = nil
    if not on(ui.smartCombo) or not on(ui.mainItems) or not alive(me) then
      G.threats = nil
      return
    end
    local radius=math.max(100,math.min(3000,num(ui.threatRadius,3000)))
    local records=G.threats or {}
    G.threats=records
    for id,r in pairs(records) do
      if now<r.at or now-r.at>6 or (r.distance or 0)>radius or Try(Entity.IsAlive,r.enemy)==false
        or not selected(Plan.ults,r.ultimate) then records[id]=nil
      else r.score,r.seen=0,false end
    end
    local center,team=pos(me),teamOf(me)
    if not center or not team then return end
    local enemies
    if Hero and Hero.GetLastMaphackPos and Heroes.GetAll then
      enemies=Perf.members()
    else
      enemies=Try(Heroes.InRadius,center,radius,team,Enum.TeamType.TEAM_ENEMY,false,true) or Perf.empty
    end
    for _,enemy in ipairs(enemies) do
      local side=teamOf(enemy)
      if side and side~=team and alive(enemy) and Try(NPC.IsIllusion,enemy)~=true then
        local name=Try(NPC.GetUnitName,enemy)
        local spells=dangerByHero[name]
        local copy=name=="npc_dota_hero_rubick" or name=="npc_dota_hero_morphling"
        local id=idx(enemy)
        if id~=0 and (spells or copy) then
          local p,at,seen=Effects.lastPosition(enemy,now)
          local distance=p and dist(center,p)
          if distance and distance<=radius then
            local r=records[id]
            if not r or r.enemy~=enemy or seen or at>r.at then
              local known,score,ultimate=assess(enemy,spells,copy,heroKey and seen)
              if known then
                if not r or r.enemy~=enemy then r={enemy=enemy} records[id]=r end
                r.at,r.score,r.seen,r.ultimate,r.distance=at,score,seen,ultimate,distance
                if not r.inventoryAt or now-r.inventoryAt>=0.2 then
                  r.dispel,r.inventoryAt=hasCleanse(enemy),now
                end
              elseif seen then records[id]=nil end
            end
          end
        elseif name then records[id]=nil end
      end
    end
  end

  local function safeTarget(enemy,now)
    if not targetable(enemy) or not visible(enemy) or debuffImmune(enemy) or counterspell(enemy)
      or Try(NPC.IsLinkensProtected,enemy)==true or has(enemy,"modifier_item_lotus_orb_active")
      or has(enemy,"modifier_item_mirror_shield") then return false end
    local st=MS()
    if hasState(enemy,st.MODIFIER_STATE_STUNNED) or hasState(enemy,st.MODIFIER_STATE_HEXED)
      or hasState(enemy,st.MODIFIER_STATE_SILENCED) or hasState(enemy,st.MODIFIER_STATE_NIGHTMARED)
      or hasState(enemy,st.MODIFIER_STATE_COMMAND_RESTRICTED)
      or (st.MODIFIER_STATE_UNTARGETABLE and hasState(enemy,st.MODIFIER_STATE_UNTARGETABLE)) then return false end
    Effects.observe(enemy,now)
    return not openerPending(enemy,now) and not openerPending(enemy,now,"silence")
      and not Effects.blocked(enemy,HEX,now) and not Effects.blocked(enemy,BLOOD,now)
  end

  function Effects.smartCombo(me,s,now,reserveOnly)
    local records=G.threats
    if not records or not next(records) then return false end
    local hex=selected(Plan.reserve,HEX) and Plan.allows(Plan.main,HEX) and useItem(me,s,HEX,now)
    local silence=selected(Plan.reserve,BLOOD) and Plan.allows(Plan.main,BLOOD) and useItem(me,s,BLOOD,now)
    local silenceKey=BLOOD
    if not silence and selected(Plan.reserve,ORCHID) and Plan.allows(Plan.main,ORCHID) then silence,silenceKey=useItem(me,s,ORCHID,now),ORCHID end
    if not hex and not silence then return false end
    local locks=G.smartLocks or {}
    G.smartLocks=locks
    Perf.clear(locks)
    local up,bonus=pos(me),castBonus(me)
    local hexRange = hex and Try(Ability.GetCastRange,hex) or 0
    local silenceRange = silence and Try(Ability.GetCastRange,silence) or 0
    if hexRange<=0 then hexRange=800 end
    if silenceRange<=0 then silenceRange=900 end
    local best,chosen,key,score,distance,bestID=nil,nil,nil,0,math.huge,math.huge
    for id,r in pairs(records) do
      if hex and silence and r.seen and r.inventoryAt~=now then
        r.dispel,r.inventoryAt=hasCleanse(r.enemy),now
      end
      local useHex=hex and (r.dispel or not silence)
      local it=useHex and hex or silence
      local k=useHex and HEX or silenceKey
      locks[k]=true
      if r.score>0 and up then
        local p=pos(r.enemy)
        local d=p and dist(up,p) or math.huge
        local range=useHex and hexRange or silenceRange
        if d<=range+bonus and (r.score>score or (r.score==score and
          (d<distance or (d==distance and id<bestID)))) and safeTarget(r.enemy,now) then
          best,chosen,key,score,distance,bestID=r.enemy,it,k,r.score,d,id
        end
      end
    end
    G.smartOwner=me
    if reserveOnly or not best then return false end
    if not Effects.cast(me,s,best,now,chosen,key.." (smart combo)",best,nil) then return false end
    if key==HEX then fightCast(me,s,best,now,"opener","lastHoldAt")
    else fightCast(me,s,best,now,"silence","lastSilenceAt") end
    if on(ui.debug) then Note("smart combo %s -> threat",Journal.action(key)) end
    return true
  end
end

function Effects.silence(u,s,h,now,d,key)
  local q = fightState(h,now)
  local it = useItem(u,s,key,now)
  if not it or openerPending(h,now,"silence") or now-q.lastSilenceAt <= 0.45 then return false end
  local range = Try(Ability.GetCastRange,it) or 0
  if d > (range > 0 and range or 900) + castBonus(u) then return false end
  if not Effects.cast(u,s,h,now,it,key,h,nil) then return false end
  fightCast(u,s,h,now,"silence","lastSilenceAt")
  return true
end

function Effects.offer(partner,h,now,key)
  if not partner or not alive(partner) then return false end
  local q,ds = fightState(h,now),unitState(partner)
  local it = useItem(partner,ds,key,now)
  if not it or Effects.blocked(h,key,now) then return false end
  if key == "item_bloodthorn" and (openerPending(h,now,"silence") or now-q.lastSilenceAt <= 0.45) then return false end
  local dp, tp = pos(partner),pos(h)
  local range = Try(Ability.GetCastRange,it) or 0
  if not dp or not tp or dist(dp,tp) > (range > 0 and range or 900)+castBonus(partner)
    or not ready(partner,ds,now) then return false end
  q.yields = q.yields or {}
  local at = q.yields[key]
  if not at or now-at > 1 then q.yields[key]=now return true end
  return now-at < 0.15
end
local function holdChain(u, s, h, now, d, immune, lotus, seen, hexOnly, after, only)
  local q = fightState(h, now)
  if openerPending(h, now) or heldLeft(h) >= 0.3 + Spec.LATENCY or now - q.lastHoldAt <= 0.45 then return false end
  local best, bestIt
  for _, hs in ipairs(Spec.HOLDS) do
    local it = (not only or only==hs.name) and ((hs.name == "item_sheepstick") == hexOnly) and useItem(u, s, hs.name, now)
    local range = it and Try(Ability.GetCastRange, it)
    if type(range) ~= "number" or range <= 0 then range = hs.range end
    if it and holdFits(hs, immune, lotus, seen) and d <= range + castBonus(u) and not Effects.blocked(h,hs.name,now,s)
      and (best == nil or hs.hold > best.hold) then
      best, bestIt = hs, it
    end
  end
  if best == nil then return false end
  if not Effects.cast(u,s,h,now,bestIt,best.name,not best.point and h or nil,pos(h),after) then return false end
  fightCast(u, s, h, now, "opener", "lastHoldAt")
  return true
end

function Effects.linkenItem(u,s,now,d,key)
  local it = useItem(u,s,key,now)
  if not it then return end
  local range = Try(Ability.GetCastRange,it) or 0
  if d <= (range>0 and range or 900)+castBonus(u) then return it end
end

function Effects.openLinken(u,s,h,now,d,partner,canOffer)
  local q = fightState(h,now)
  if openerPending(h,now,"opener") or openerPending(h,now,"silence") then return true end
  local key = "item_bloodthorn"
  local it = Effects.linkenItem(u,s,now,d,key)
  local ds, otherD
  if not it and canOffer and alive(partner) then
    local dp,tp = pos(partner),pos(h)
    ds = unitState(partner)
    if dp and tp and ready(partner,ds,now) then otherD = dist(dp,tp) end
  end
  if not it then
    local otherBlood = otherD and Effects.linkenItem(partner,ds,now,otherD,key)
    key = "item_orchid"
    it = Effects.linkenItem(u,s,now,d,key)
    if otherBlood or (not it and otherD and Effects.linkenItem(partner,ds,now,otherD,key)) then

      q.silenceOffer = q.silenceOffer or now
      if now-q.silenceOffer < 0.15 then return true end
    end
  end
  if not it then return false end
  if Try(NPC.IsLinkensProtected,h) ~= true then return true end
  local mana = Try(NPC.GetMana,u)
  if not send(u,s,it,key.." (Linken)",h,nil,now) then return true end
  local lead = s.pending
  lead.freeAt, lead.breakLinken = nil, true
  fightCast(u,s,h,now,"linken","linkenPopUntil",0.25)
  q.silenceOffer = nil
  q.hexFollow = now+1.25

  local hex = useItem(u,s,"item_sheepstick",now)
  if not hex or not lead.aimed or not visible(h) or debuffImmune(h) or counterspell(h)
    or (on(ui.lotus) and has(h,"modifier_item_lotus_orb_active")) then return true end
  local cost = (Try(Ability.GetManaCost,it) or 0)+(Try(Ability.GetManaCost,hex) or 0)
  if type(mana)=="number" and mana<cost then return true end
  if holdChain(u,s,h,now,d,false,false,true,true,lead) then
    q.hexFollow = nil
    q.queuedHex = s.pending
  end
  return true
end

local function holdComing(x, isHero, h, immune, lotus, seen)
  if x == nil or not alive(x) or not canAct(x) then return false end
  local xp, tp = pos(x), pos(h)
  if xp == nil or tp == nil then return false end
  local d, bonus, state = dist(xp, tp), castBonus(x), unitState(x)
  local now=Try(GameRules.GetGameTime) or 0
  if pendingBusy(state,now) then return false end

  local hex=Spec.HOLDS[1]
  local it=item(x,hex.name)
  if not it or not usable(x,state,it,now) or not holdFits(hex,immune,lotus,seen)
    or Effects.blocked(h,hex.name,now) then return false end
  local range=Try(Ability.GetCastRange,it)
  if type(range)~="number" or range<=0 then range=hex.range end
  if d<=range+bonus then return true end
  if not on(isHero and ui.blink or ui.blinkD) or immune or hasState(x,MS().MODIFIER_STATE_ROOTED) then return false end
  local ar=attackRange(x)
  if d<=ar+150 then return false end
  local offset=math.min(450,ar-100)
  for _,b in ipairs(Spec.BLINKS) do
    if d<=b[2]+offset and d<=range+bonus+b[2] and usable(x,state,item(x,b[1]),now) then return true end
  end
  return false
end

local function opening(me, dbl, h, now, linken, immune, lotus, seen)
  if openerPending(h, now) then return true end
  local q = fightState(h, now)
  local open = not linken and heldLeft(h) < 0.05 and now - q.lastHoldAt > 0.6
    and ((G.heroIn and not G.omniHold and not G.duel and holdComing(me, true, h, immune, lotus, seen)) or holdComing(dbl, false, h, immune, lotus, seen))
  if not open then q.openFrom = nil return false end
  q.openFrom = q.openFrom or now
  return now - q.openFrom < 1.0
end

local function gapClose(u,s,isHero,h,now,d,ar,reach,turn,rooted,immune,seen)
  local up,tp=pos(u),pos(h)
  local chase = false
  if not isHero and on(ui.chase) and d > reach + 50 then
    local vx, vy = velocity(h, now)
    chase = vx * (tp.x - up.x) + vy * (tp.y - up.y) > 150 * d
  end
  if (d > ar + 150 or chase) and ((on(isHero and ui.blink or ui.blinkD) and not immune) or chase) and not rooted and seen then
    local standoff = math.min(450, ar - 100)
    for _, b in ipairs(Spec.BLINKS) do
      local it = useItem(u, s, b[1], now)
      if it and d <= b[2] + standoff then
        local p = predict(h, now, Spec.LATENCY + turn)
        local go = math.min(b[2] - 10, math.max(0, dist(up, p) - standoff))
        if not chase or go >= 200 then
          return send(u, s, it, b[1] .. (chase and " (chase)" or ""), nil, toward(up, p, go), now)
        end
      end
    end
  end
end

function Plan.run(p,u,s,isHero,h,now,d,ar,z,f,turn,rooted,immune,debuff,lotus,doubleCanAct)
  if not on(p.toggle) then return false end
  local owns=Plan.owned(u)
  for _,key in ipairs(p.order) do
    if not owns or owns[key] then
      if key=="item_blink" then
        if gapClose(u,s,isHero,h,now,d,ar,f.reach,turn,rooted,immune,f.seen) then return true end
      elseif key=="item_sheepstick" or key=="item_abyssal_blade" or key=="item_gungir" or key=="item_rod_of_atos" then
        if holdChain(u,s,h,now,d,debuff,lotus,f.seen,key=="item_sheepstick",nil,key) then return true end
      elseif key=="item_bloodthorn" or key=="item_orchid" then
        if f.aimed and Effects.silence(u,s,h,now,d,key) then return true end
      elseif key=="item_nullifier" then
        if f.aimed and not f.linken and Effects.nullify(u,s,h,now,d) then return true end
      elseif key=="item_harpoon" then
        local it=f.aimed and d>f.reach+25 and useItem(u,s,key,now)
        if it then
          local r=Try(Ability.GetCastRange,it) or 0
          if d<=(r>0 and r or 700)+castBonus(u) and Effects.cast(u,s,h,now,it,key,h,nil) then return true end
        end
      elseif key=="item_hand_of_midas" then
        if midas(u,s,now,"combo") then return true end
      elseif key~="item_silver_edge" and key~="item_invis_sword" and (key=="item_dagon" or item(u,key)) then
        if key=="item_manta" and isHero and G.heroIn and G.closeEnemies and #G.closeEnemies>0
          and not G.blockFields and not G.omniReserve then
          if doubleCanAct and ClosePair.start(u,Plan.partner,now) then return true end
          if ClosePair.waitForSpawn(u,now) then return true end
        end
        if burst(u,s,h,now,d,ar,z,f,key) then return true end
      end
    end
  end
  return false
end

function Plan.owned(u)
  return Perf.inventory(u,u==G.double and Perf.doubleBag or Perf.mainBag)
end

function Plan.fluxWait(isHero,partner,h,now,q)
  if not G.heroIn or not partner or not alive(partner) or not canAct(partner) or hasState(partner,MS().MODIFIER_STATE_SILENCED) then return false end
  local mainCast=q.lastFluxMain
  local nextDouble=mainCast and mainCast.confirmed and now-mainCast.confirmedAt<10
  if isHero and (not nextDouble or D.manual or now<(D.saveUntil or -100)) then return false end
  if not isHero and (G.omniHold or G.duel or nextDouble) then return false end
  local ab=Try(NPC.GetAbility,partner,"arc_warden_flux")
  local a,b=pos(partner),pos(h)
  if not ab or not a or not b or dist(a,b)>fluxReach(partner,ab) then return false end
  return usable(partner,unitState(partner),ab,now)
end

function Entry.open(u,s,h,now,d,partner,q,linken)
  local a=G.arrival
  if not a then return false end
  local mana=Try(NPC.GetMana,u) or 0
  if a.blink and d>hulls(u,h)+2 then
    local ab,key,r=Entry.blink(u,mana)
    if ab and usable(u,s,ab,now) then
      local p=Entry.point(pos(u),pos(h),r,hulls(u,h))
      if p and dist(pos(u),p)>1 and Entry.choose(u,Plan.clone,
        mana-(Try(Ability.GetManaCost,ab) or 0),dist(p,pos(h)),true) then
        if send(u,s,ab,key,nil,p,now) then
          s.pending.freeAt=nil
          a.blink=false
        end
        return true
      end
    end
  end
  G.arrival=nil
  if linken then
    if Effects.openLinken(u,s,h,now,d,nil,false) then return true end
    return false
  end
  local key=Entry.choose(u,Plan.clone,mana,d)
  if key=="item_sheepstick" then return holdChain(u,s,h,now,d,false,false,true,true,nil,key) end
  if key=="item_bloodthorn" or key=="item_orchid" then return Effects.silence(u,s,h,now,d,key) end
  if key=="arc_warden_flux" and (not on(ui.fluxChain) or
    not Effects.blocked(h,key,now) and not Plan.fluxWait(false,partner,h,now,q)) then
    local ab=Try(NPC.GetAbility,u,key)
    if usable(u,s,ab,now) and send(u,s,ab,"flux",h,nil,now) then
      s.lastFluxAt,q.lastFluxMain=now,nil
      Effects.track(s,h,key,now)
      return true
    end
  end
  return false
end

function Entry.manualBlink(me)
  if hasState(me,MS().MODIFIER_STATE_MUTED) or hasState(me,MS().MODIFIER_STATE_ROOTED) then return false end
  for _,b in ipairs(Spec.BLINKS) do
    local it=Try(NPC.GetItem,me,b[1],true)
    if it and castable(me,it) and (Try(Ability.GetCooldown,it) or 0)<=0 then return true end
  end
  return false
end

function Entry.breaker(u,s,now,d)
  return Effects.linkenItem(u,s,now,d,"item_bloodthorn") or Effects.linkenItem(u,s,now,d,"item_orchid")
end

function Entry.finishHex(u,s,h,now,d,canSend,q)
  local key="item_sheepstick"
  local it=useItem(u,s,key,now)
  if not it or d>Entry.range(u,it,key) then return false end
  if canSend and holdChain(u,s,h,now,d,false,false,true,true) then
    q.queuedHex,q.hexFollow=s.pending,nil
  end
  return true
end

function Entry.sequence(me,hs,db,ds,h,now,shield)
  local q=fightState(h,now)
  local tp=pos(h)
  if not tp then return false end
  local md=me and pos(me) and dist(pos(me),tp)
  local dd=db and pos(db) and dist(pos(db),tp)
  local main=md and ready(me,hs,now)
  local clone=dd and ready(db,ds,now)
  local saved=main and manaBoots(me,hs,now)
  local helped=clone and manaBoots(db,ds,now)
  if not saved and main and G.threats then
    saved=Effects.smartCombo(me,hs,now,not shield or G.summon or q.queuedHex)
  end
  if saved then main,md=false,nil end
  if helped then clone,dd=false,nil end
  if q.queuedHex then
    if q.opener and q.opener.cast==q.queuedHex and openerPending(h,now) then return true end
    if not q.queuedHex.confirmed and not shield then q.hexFollow=now+1.25 end
    q.queuedHex=nil
  end
  if not shield then
    if q.hexFollow and now<=q.hexFollow and now-q.lastHoldAt>0.45 and heldLeft(h)<0.3+Spec.LATENCY
      and not Effects.blocked(h,"item_sheepstick",now) then
      if dd and canAct(db) and Entry.finishHex(db,ds,h,now,dd,clone,q) then return true end
      if md and canAct(me) and Entry.finishHex(me,hs,h,now,md,main,q) then return true end
      local hex=dd and useItem(db,ds,"item_sheepstick",now)
      if hex and canAct(db) and not hasState(db,MS().MODIFIER_STATE_ROOTED) then
        local gap=dd-Entry.range(db,hex,"item_sheepstick")
        if gap>0 and gap<=(Try(NPC.GetMoveSpeed,db) or 300)*(q.hexFollow-now) then
          if clone and now-(q.hexStepAt or -100)>0.15 then
            local p=toward(pos(db),tp,math.min(dd,gap+60))
            if direct(db,ORDER.move,nil,p,nil) or OrderControl.orderCall(db,NPC.MoveTo,db,p,false,false,false,false,"arcw_lua") then
              q.hexStepAt,ds.attackSentAt=now,nil
            end
          end
          return true
        end
      end
    end
    q.hexFollow=nil
    return saved or helped
  end
  if G.summon or openerPending(h,now,"linken") or now<=q.linkenPopUntil then return true end
  if dd and ds.pending and Plan.key(ds.pending.key)=="item_blink" and pendingBusy(ds,now) then return true end
  local jump,key,range,point
  if dd and canAct(db) and dd>hulls(db,h)+2 then
    jump,key,range=Entry.blink(db,Try(NPC.GetMana,db) or 0)
    if jump and usable(db,ds,jump,now) then
      point=Entry.point(pos(db),tp,range,hulls(db,h))
      if point and (dist(point,tp)>=dd or dist(pos(db),point)<=1) then point=nil end
    end
  end
  local gap=point and dist(point,tp) or dd
  local breaker=gap and canAct(db) and Entry.breaker(db,ds,now,gap)
  if not breaker and main and on(ui.double) and not hasState(me,MS().MODIFIER_STATE_SILENCED)
    and (on(ui.tdAtTarget) or md<Spec.TEMPEST_NEAR)
    and comboSpawn.start(me,hs,G.double,h,now,md,attackRange(me)) then return true end
  if point and (breaker or gap<=attackRange(db)+hulls(db,h) or Entry.choose(db,Plan.clone,Try(NPC.GetMana,db) or 0,gap)) then
    if clone and send(db,ds,jump,key,nil,point,now) then
      ds.pending.freeAt,G.arrival=nil,nil
      q.hexFollow=now+1.25
    end
    return true
  end
  if breaker then
    G.arrival=nil
    if clone then Effects.openLinken(db,ds,h,now,dd,nil,false) end
    return true
  end
  if G.waitBlink and md and canAct(me) then
    for _,n in ipairs({"item_bloodthorn","item_orchid"}) do
      local it=Plan.allows(Plan.main,n) and Try(NPC.GetItem,me,n,true)
      if it and usable(me,hs,it,now) then return true end
    end
  end
  if md and canAct(me) and Entry.breaker(me,hs,now,md) then
    if main then Effects.openLinken(me,hs,h,now,md,nil,false) end
    return true
  end
  if openerPending(h,now) or openerPending(h,now,"silence") then return true end
  local u,s,flux
  if main and not hasState(me,MS().MODIFIER_STATE_SILENCED) then
    local a=Try(NPC.GetAbility,me,"arc_warden_flux")
    if usable(me,hs,a,now) and md<=fluxReach(me,a) then u,s,flux=me,hs,a end
  end
  if not flux and clone and not hasState(db,MS().MODIFIER_STATE_SILENCED) then
    local a=Try(NPC.GetAbility,db,"arc_warden_flux")
    if usable(db,ds,a,now) and dd<=fluxReach(db,a) then u,s,flux=db,ds,a end
  end
  if flux then
    if send(u,s,flux,"flux (Linken)",h,nil,now) then
      s.pending.freeAt,s.lastFluxAt=nil,now
      fightCast(u,s,h,now,"linken","linkenPopUntil",0.25)
      q.hexFollow,G.arrival=now+1.25,nil
    end
    return true
  end
  return saved or helped
end


local function combatStep(u, s, isHero, partner, h, now, loss, z, doubleCanAct)
  local up, tp = pos(u), pos(h)
  if up == nil or tp == nil then return end
  local q = fightState(h, now)
  Effects.observe(h,now)
  local d = dist(up, tp)
  local ar = attackRange(u)
  local silenced = hasState(u, MS().MODIFIER_STATE_SILENCED)
  local rooted = hasState(u, MS().MODIFIER_STATE_ROOTED)
  local immune = hasState(h, MS().MODIFIER_STATE_MAGIC_IMMUNE)
  local debuff = debuffImmune(h)
  local linken = Try(NPC.IsLinkensProtected, h) == true
  local lotus = counterspell(h) or (on(ui.lotus) and has(h, "modifier_item_lotus_orb_active"))
  local seen = visible(h)
  local spellOk = not immune and seen
  local aimed = spellOk and not lotus and not debuff
  local reach = ar + hulls(u, h)
  local f = { linken = linken, spellOk = spellOk, aimed = aimed, seen = seen, reach = reach }
  local flux = Try(NPC.GetAbility, u, "arc_warden_flux")
  local turn = Try(NPC.GetTimeToFacePosition, u, tp) or 0

  if manaBoots(u,s,now) then return end
  local custom=not Plan.noItems and Plan.current and Plan.current.custom and on(Plan.current.toggle) and not linken
  local chain=on(ui.fluxChain)
  if isHero and G.heroIn and G.threats and G.smartOwner~=u and Effects.smartCombo(u,s,now) then return end
  if G.heroIn and G.closeEnemies and #G.closeEnemies>0 and not G.blockFields and not G.omniReserve
    and (isHero or partner) and ClosePair.waitManta(isHero and s or unitState(partner),now) then return end

  if G.heroIn and not G.omniReserve and not G.blockFields and G.pair and G.pair.close and not G.pair.doubleDone then
    if isHero then return end
    if ClosePair.finish(u,s,now) then return true end
  end
  if isHero and G.closeZone and ClosePair.stay(u,s,up,now) then return end
  if q.queuedHex then
    if q.opener and q.opener.cast == q.queuedHex and openerPending(h,now,"opener") then return end
    q.queuedHex = nil
  end
  if linken and (openerPending(h,now,"linken") or now<=q.linkenPopUntil) then return end
  if not linken then
    q.silenceOffer = nil
    if q.hexFollow then
      if now <= q.hexFollow and aimed then
        if holdChain(u,s,h,now,d,debuff,lotus,seen,true) then q.hexFollow=nil return end
        if isHero and doubleCanAct and holdComing(partner,false,h,debuff,lotus,seen) then return end
      end
      q.hexFollow = nil
    end
  end

  local near=on(ui.tdAtTarget)
  if isHero and near and on(ui.double) and not silenced and aimed
    and comboSpawn.start(u,s,partner,h,now,d,ar) then return true end
  if not isHero and G.held and aimed and Entry.open(u,s,h,now,d,partner,q,linken) then return true end
  if sneak(u,s,h,now,d,ar,reach,loss) then return end
  if linken then
    if aimed and Effects.openLinken(u,s,h,now,d,partner,isHero and doubleCanAct) then return end

    if aimed then
      if not silenced and usable(u,s,flux,now) and d <= fluxReach(u,flux)
        and not (chain and not isHero and Plan.fluxWait(false,partner,h,now,q)) then
        if send(u,s,flux,"flux (Linken)",h,nil,now) then
          s.pending.freeAt, s.lastFluxAt = nil, now
          fightCast(u,s,h,now,"linken","linkenPopUntil",0.25)
          return true
        end
        return
      end

      if isHero and doubleCanAct and partner and alive(partner) then
        local ds, dp = unitState(partner), pos(partner)
        local other = Try(NPC.GetAbility, partner, "arc_warden_flux")
        if dp and not hasState(partner,MS().MODIFIER_STATE_SILENCED) and ready(partner,ds,now)
          and usable(partner,ds,other,now) and dist(dp,tp) <= fluxReach(partner,other) then
          q.offerAt = q.offerAt or now
          if now - q.offerAt < 0.15 then return end
        end
      end
    end
  else
    q.offerAt = nil
  end
  if not linken and not custom then
    if aimed and Effects.nullify(u,s,h,now,d) then return end
    if holdChain(u,s,h,now,d,debuff,lotus,seen,true) then return end
    if not openerPending(h,now) and aimed and Effects.silence(u,s,h,now,d,"item_orchid") then return end
  end
  local holdFirst = not custom and opening(isHero and u or partner, isHero and partner or u, h, now, linken, debuff, lotus, seen)

  if isHero and now >= (D.saveUntil or -100) and on(ui.double) and not silenced and not near and d < Spec.TEMPEST_NEAR then
    if comboSpawn.start(u, s, partner, h, now, d, ar) then return true end
  end

  if custom and Plan.run(Plan.current,u,s,isHero,h,now,d,ar,z,f,turn,rooted,immune,debuff,lotus,doubleCanAct) then return end
  if not custom and gapClose(u,s,isHero,h,now,d,ar,reach,turn,rooted,immune,seen) then return true end
  if not isHero and G.held and seen and not rooted and not G.escape and d>reach+50
    and on(ui.pikeChase) and on(ui.cloneItems) and facingOff(u,tp)<0.16 then
    local pike=useItem(u,s,"item_hurricane_pike",now)
    if pike and d>Forecast.value(pike,{"push_length"},600)*0.55 then
      if send(u,s,pike,"item_hurricane_pike (chase)",u,nil,now) then
        s.pending.freeAt=nil
        return true
      end
    end
  end
  local harpoon = not custom and d > reach + 25 and useItem(u, s, "item_harpoon", now)
  if harpoon and aimed and not linken and d < 700 + castBonus(u) and not Effects.blocked(h,"item_harpoon",now) then
    return Effects.cast(u,s,h,now,harpoon,"item_harpoon",h,nil)
  end
  if linken and aimed then
    for _, n in ipairs(Spec.LINKEN_POP) do
      local reserved = (n=="item_sheepstick" or n=="item_bloodthorn" or n=="item_orchid")
      local it = not reserved and useItem(u,s,n,now)
      local r = it and ((Try(Ability.GetCastRange, it) or 0) + castBonus(u)) or 0
      if it and not Effects.blocked(h,n,now) and d < r + ((ar > 250 and r < ar - 100) and 30 or 100) then
        if send(u, s, it, n .. " (Linken)", h, nil, now) then
          fightCast(u, s, h, now, "linken", "linkenPopUntil", 0.35)
          return true
        end
      end
    end
  elseif not linken and not custom then
    if holdFirst then return end
    if aimed and Effects.silence(u,s,h,now,d,"item_bloodthorn") then return end
    if isHero and doubleCanAct and aimed and Effects.offer(partner,h,now,"item_bloodthorn") then return end
    if holdChain(u,s,h,now,d,debuff,lotus,seen,false) then return end
  end

  local dedicated = G.heroIn and not G.omniReserve and G.closeEnemies ~= nil
  if dedicated and not G.blockFields and #G.closeEnemies>0 and not G.closeZone and not G.pair then
    if isHero and doubleCanAct and ClosePair.start(u,partner,now) then return true end
    if G.summon and ClosePair.waitForSpawn(isHero and u or partner,now) then return end
  end

  if aimed and not linken and not silenced and now-s.lastFluxAt>0.45
    and usable(u,s,flux,now) and d<=fluxReach(u,flux)
    and (not chain or not Effects.blocked(h,"arc_warden_flux",now) and not (Plan.fluxWait(isHero,partner,h,now,q))) then
    if send(u,s,flux,"flux",h,nil,now) then
      s.lastFluxAt=now
      q.lastFluxMain=chain and isHero and s.pending or nil
      Effects.track(s,h,"arc_warden_flux",now)
      return true
    end
  end

  local independent = not isHero and G.omniReserve
  local fieldKey = G.heroIn or (not isHero and G.omniHold and G.held)
  local mf = fieldKey and not G.blockFields and not dedicated and on(ui.cField)
    and not (isHero and G.omniReserve) and ClosePair.fieldReady(u,s,now)
  local half = not G.omniReserve and ClosePair.pairHalf(isHero) or nil
  if mf and (half or z.focused or loss > 0.08 or (d <= reach + 30 and (independent or now - G.lastFieldAt > 0.45))) then
    if not G.omniReserve and half == nil and G.pair == nil and partner
      and (G.heroFocused or G.heroLoss > 0.08 or (isHero and G.heroAttackers > 0)) then

      local hero = isHero and u or partner
      local hp, hs = pos(hero), G.heroSpots or Perf.empty
      ClosePair.preparePair(hero, isHero and partner or u, (hp and #hs > 0) and (ClosePair.lensToward(hp, hs, tp)) or tp, now)
      half = ClosePair.pairHalf(isHero)
    end
    if half then return ClosePair.castHalf(u, s, isHero, now) end
    if not inField(u, up, now) then

      local sp = z.spots or Perf.empty
      if (z.focused or loss > 0.08) and #sp > 0 then
        local mkb = 0
        for _, a in ipairs(sp) do if a.mkb then mkb = mkb + 1 end end
        if mkb < #sp and ClosePair.castField(u, s, (ClosePair.singleField(up, sp)), "magnetic field (off the attackers)", now) then return true end
      else
        if ClosePair.castField(u, s, toward(up, tp, 50), "magnetic field", now) then return true end
      end
    end
  end

  if not custom and burst(u, s, h, now, d, ar, z, f) then return end

  local spark = Try(NPC.GetAbility, u, "arc_warden_spark_wraith")
  if on(isHero and ui.sparkH or ui.sparkD) and seen and not silenced and not immune
    and now - s.lastSparkAt > 0.5 and usable(u,s,spark,now) then
    local follow=q.spark and q.spark.cast.confirmed and now-q.spark.cast.confirmedAt<=q.spark.activation+0.5
    if follow or not Effects.blocked(h,"arc_warden_spark_wraith",now) then
      local search=Forecast.value(spark,{"search_radius","radius"},Spec.SPARK_SEARCH)
      local aim,pred,range,score,previous,count,held=sparkAim(u,h,now,search)
      if dist(up,aim)<=range and dist(aim,pred)<=search and send(u,s,spark,"spark wraith",nil,aim,now) then
        s.lastSparkAt=now
        Effects.track(s,h,"arc_warden_spark_wraith",now)
        Forecast.record(q,s,spark,aim,q.effects.arc_warden_spark_wraith.duration,search,score,previous,count,held)
        return true
      end
    end
  end

  if not custom and midas(u, s, now, "combo") then return end
  if isHero and not dedicated and ClosePair.lensStay(u, s, h, now, up, tp, d, reach) then return end
  if s.renewAt~=now then attack(u, s, h, now, d, ar) end
end

local function step(u,s,isHero,partner,h,now,loss,z,doubleCanAct)
  Plan.noItems=not isHero and not G.held and u or nil

    Plan.actor,Plan.partner,Plan.current=u,partner,isHero and Plan.main or Plan.clone

  local result=combatStep(u,s,isHero,partner,h,now,loss,z,doubleCanAct)
  Plan.actor,Plan.partner,Plan.current,Plan.noItems=nil,nil,nil,nil
  return result
end

local function unitsJoin(me, dbl, h, now)
  if now - G.unitsAt < 0.06 then return end
  G.unitsAt = now
  if not Perf.auxOpen(now) then return end
  local player=Try(Players.GetLocal)
  local pid=player and Try(Player.GetPlayerID,player)
  if pid==nil then return end
  local selected=Perf.selected or {}
  Perf.selected=selected
  Perf.clear(selected)
  for _,u in ipairs(Try(Player.GetSelectedUnits,player) or Perf.empty) do selected[idx(u)]=true end

  if not Perf.auxOpen(now) then return end
  local tp,mp=pos(h),pos(me)
  if tp==nil or hasState(h,MS().MODIFIER_STATE_ATTACK_IMMUNE) then return end
  local hi, mi, di = idx(h), idx(me), idx(dbl)
  local seen,units=Perf.joinSeen or {},Perf.joinUnits or {}
  Perf.joinSeen,Perf.joinUnits=seen,units
  Perf.clear(seen)
  Perf.clear(units)
  for _, c in ipairs({ tp, mp }) do
    for _, u in ipairs(c and Try(NPCs.InRadius, c, 1600, teamOf(me), Enum.TeamType.TEAM_FRIEND, false, true) or Perf.empty) do
      local i = idx(u)
      if not seen[i] then seen[i] = true; units[#units + 1] = u end
    end
  end

  local start = G.joinCursor or 0
  for offset=0,#units-1 do
    if not Perf.auxOpen(now) then break end
    local cursor = ((start+offset) % #units)+1
    local u = units[cursor]
    local i = idx(u)
    local illusion = Try(NPC.IsIllusion, u) == true
    if i ~= mi and i ~= di and (not G.nightmare or G.nightmare.actor~=u)
      and alive(u) and Try(NPC.IsControllableByPlayer, u, pid) == true
      and Try(NPC.IsCourier, u) ~= true and Try(NPC.IsStructure, u) ~= true and Try(NPC.IsWard, u) ~= true
      and not (illusion and (selected[i] or now < (G.imageManual[i] or 0) or hasState(u,MS().MODIFIER_STATE_NIGHTMARED))) and (Try(NPC.GetTrueMaximumDamage, u) or 1) > 0
      and Try(NPC.IsChannellingAbility, u) ~= true then
      local a = G.unitAttack[i]
      if a and a.actor ~= u then a = nil end
      local hits = apiAttackTarget(u)
      local elsewhere = a ~= nil and now - a.at > 0.2 and ((hits ~= nil and idx(hits) ~= hi)
        or (hits == nil and now - a.at > 0.5 and Try(NPC.IsAttacking, u) == true and facingOff(u, tp) > 0.6))
      local idle = a ~= nil and now - a.at > 0.5 and Try(NPC.IsAttacking, u) ~= true
      if a == nil or a.target ~= hi or elsewhere or idle then
        if Perf.aux(now,OrderControl.attackOrder,player,u,h) then
          G.unitAttack[i] = { actor = u, target = hi, at = now }
          G.joinCursor = cursor
        end
      end
    end
  end
end

local function lifeLeft(u, now)
  local l = math.max(modLeft(u, Spec.DOUBLE_MOD, now), modLeft(u, "modifier_kill", now))
  if l <= 0 and D.bornAt then l = D.bornAt + D.lasts - now end
  if l <= 0 then return nil end
  return l
end

local function transferBuff(u,s,me,now,key,distance,fallback)
  local it=useItem(u,s,key,now,0)
  if not it or (Try(Ability.GetCooldown,it) or 0)>0 then return false end
  local range=tonumber(Try(Ability.GetCastRange,it)) or 0
  if distance>(range>0 and range or fallback)+castBonus(u) or not OrderControl.castMode(it,me) then return false end
  if not send(u,s,it,key.." (main hero)",me,nil,now) then return false end
  s.pending.freeAt=nil
  return true
end

local function protectMain(u,s,me,now)
  if not on(ui.autoSphere) or not u or u==me or not alive(u) or not targetable(me) or teamOf(u)~=teamOf(me) then return false end
  if G.pair and G.pair.heroDone and not G.pair.doubleDone then return false end
  if G.closeEnemies and #G.closeEnemies>0 and not G.blockFields and ClosePair.waitManta(unitState(me),now) then return false end
  local a,b=pos(u),pos(me)
  if not a or not b then return false end
  local d=dist(a,b)
  return transferBuff(u,s,me,now,"item_sphere",d,700) or transferBuff(u,s,me,now,"item_mjollnir",d,800)
end

function Duel.walk(dbl,s,goal,now)
  if hasState(dbl,MS().MODIFIER_STATE_ROOTED) then return end
  local w=G.duelWalk
  if w and w.actor==dbl and w.birth==D.bornAt and now-w.at<0.8
    and (now-w.at<0.18 or (dist(w.goal,goal)<85 and Try(NPC.IsRunning,dbl)~=false)) then return end
  if direct(dbl,ORDER.move,nil,goal,nil) or OrderControl.orderCall(dbl,NPC.MoveTo,dbl,goal,false,false,false,false,"arcw_lua") then
    G.duelWalk={actor=dbl,birth=D.bornAt,at=now,goal=goal,stamp=G.unitOrderAt[idx(dbl)]}
    s.attackSentAt=nil
    s.nextOrder=now
  end
end

function Duel.release(dbl,s,now)
  local w=G.duelWalk
  G.duel=nil
  if w and w.actor==dbl and w.birth==D.bornAt and alive(dbl)
    and G.unitOrderAt and G.unitOrderAt[idx(dbl)]==w.stamp then
    w.stopBy=w.stopBy or now+0.45
    if not ready(dbl,s,now) then
      if now<w.stopBy then return true end
    else
      local player=Try(Players.GetLocal)
      if not direct(dbl,ORDER.hold,nil,pos(dbl),nil) and player then
        OrderControl.orderCall(dbl,Player.HoldPosition,player,dbl,false,false,false,"arcw_lua")
      end
    end
  end
  G.duelWalk=nil
  return false
end

function Duel.aim(mp,lp,dp,range)
  local gap,d=dist(mp,lp),dist(mp,dp)
  if gap<1 or d>range+Spec.FIELD_RADIUS then return end
  local margin=math.min(60,gap/2)
  for pass=1,4 do
    local radius=Spec.FIELD_RADIUS-margin
    local function valid(p)
      return dist(dp,p)<=range+0.001 and dist(mp,p)<=radius+0.001
        and dist(lp,p)>=Spec.FIELD_RADIUS+margin-0.001
    end
    local p=Vector(mp.x+(mp.x-lp.x)*radius/gap,mp.y+(mp.y-lp.y)*radius/gap,mp.z)
    if valid(p) then return p end
    if d>0 and d<=range+radius and d>=math.abs(range-radius) then
      local x=(radius*radius+d*d-range*range)/(2*d)
      local y=math.sqrt(math.max(0,radius*radius-x*x))
      local vx,vy=(dp.x-mp.x)/d,(dp.y-mp.y)/d
      local a=Vector(mp.x+vx*x-vy*y,mp.y+vy*x+vx*y,mp.z)
      local b=Vector(mp.x+vx*x+vy*y,mp.y+vy*x-vx*y,mp.z)
      local best=dist(a,lp)>dist(b,lp) and a or b
      if valid(best) then return best end
    end
    margin=margin*0.5
  end
end

function Duel.protect(r,me,dbl,s,now)
  local mp,lp,dp=pos(me),pos(r.enemy),pos(dbl)
  if not mp or not lp or not dp then return end
  for _,f in ipairs(G.fields) do
    if f.confirmed and now>=f.at and now<f.at+f.lasts and dist(mp,f.pos)<Spec.FIELD_RADIUS
      and dist(lp,f.pos)>Spec.FIELD_RADIUS then return end
  end
  local w=Try(NPC.GetAbility,dbl,Spec.FIELD)
  if not w or (Try(Ability.GetLevel,w) or 1)<1 or inFlight(s,Spec.FIELD) then return end
  local c=Duel.aim(mp,lp,dp,ClosePair.range(dbl,w))
  if not c then
    Duel.walk(dbl,s,mp,now)
  elseif ClosePair.fieldReady(dbl,s,now) and ClosePair.castField(dbl,s,c,"magnetic field (Duel)",now) then
    G.duelWalk=nil
    s.pending.freeAt=nil
    r.cast=s.pending
  end
end

function Duel.after(r,me,dbl,ds,now)
  local hs=unitState(me)
  local hp,dp=pos(me),pos(dbl)
  if not hp or not dp or now-r.ended>3 then return Duel.release(dbl,ds,now) end
  if not r.pair then
    local mf,df=Try(NPC.GetAbility,me,Spec.FIELD),Try(NPC.GetAbility,dbl,Spec.FIELD)
    for _,w in ipairs({mf or false,df or false}) do
      if not w or (Try(Ability.GetLevel,w) or 1)<1 or (Try(Ability.GetCooldown,w) or 0)>3-(now-r.ended) then
        return Duel.release(dbl,ds,now)
      end
    end
    if not ready(dbl,ds,now) then return true end
    local enemy=r.enemy
    local threat=(alive(enemy) and pos(enemy)) or r.last or hp
    local a,b=ClosePair.plan(me,dbl,hp,dp,mf,df,{{unit=enemy,p=threat}},num(ui.pairMargin,0),true)
    if not a then Duel.walk(dbl,ds,hp,now) return true end
    if not ready(me,hs,now) or not ClosePair.fieldReady(me,hs,now) or not ClosePair.fieldReady(dbl,ds,now) then return true end
    if not ClosePair.castField(me,hs,a,"magnetic field (after Duel, main)",now) then return true end
    hs.pending.freeAt=nil
    r.pair={main=me,center=hp,hero=a,double=b,first=hs.pending.field,at=now}
    local p=r.pair
  if now>p.at then pendingBusy(hs,now) end
    hs.pending.onRefuse=function() p.failed=true if G.closeZone==p then G.closeZone=nil end end
  end
  local p=r.pair
  if now>p.at then pendingBusy(hs,now) end
  if p.failed or now-p.at>0.5 or dist(hp,p.hero)>=Spec.FIELD_RADIUS or dist(hp,p.double)>=Spec.FIELD_RADIUS then
    return Duel.release(dbl,ds,now)
  end
  if ready(dbl,ds,now) then
    local df=ClosePair.fieldReady(dbl,ds,now)
    if df and dist(dp,p.double)<=ClosePair.range(dbl,df)+0.001
      and ClosePair.castField(dbl,ds,p.double,"magnetic field (after Duel, Double)",now) then
      ds.pending.freeAt=nil
      p.second=ds.pending.field
      ds.pending.onRefuse=function() if G.closeZone==p then G.closeZone=nil end end
      if G.closeEnemies then G.closeZone=p end
      G.duel,G.duelWalk=nil,nil
    end
  end
  return true
end

function Duel.tick(me,dbl,ds,now,loss,z,blocked)
  if not dbl or not ds or not on(ui.aField) or not alive(me) or not alive(dbl) then
    return Duel.release(dbl,ds,now)
  end
  local r=G.duel
  if r and (r.main~=me or r.actor~=dbl or r.birth~=D.bornAt) then
    G.duel,G.duelWalk,r=nil,nil,nil
  end
  local mod=Try(NPC.GetModifier,me,Duel.mod)
  if not mod then
    if r and not r.ended and has(me,Duel.mod) then return true end
    if not r or not r.blade then return Duel.release(dbl,ds,now) end
    r.ended=r.ended or now
    G.blockFields,G.pair=true,nil
    if blocked then return true end
    return Duel.after(r,me,dbl,ds,now)
  end
  local enemy=Try(Modifier.GetCaster,mod)
  if not enemy and r and not r.ended then enemy=r.enemy end
  if not Duel.enemy(me,enemy) then

    if r and r.blade and not r.ended and r.enemy==enemy and not alive(enemy) then
      G.blockFields,G.pair=true,nil
      return true
    end
    return Duel.release(dbl,ds,now)
  end
  if not r or r.ended or r.enemy~=enemy then
    r={main=me,actor=dbl,birth=D.bornAt,enemy=enemy}
    G.duel=r
    ds.attackSentAt=nil
  end
  r.last=pos(enemy) or r.last
  r.blade=r.blade or has(enemy,Duel.reflect)
  G.blockFields,G.pair,G.closeZone=true,nil,nil
  if blocked or not ready(dbl,ds,now) then return true end
  if r.blade then

    if protectMain(dbl,ds,me,now) then return true end
    if targetable(enemy) then
      velocity(enemy,now)
      step(dbl,ds,false,me,enemy,now,loss,z)
    end
  else

    local before=G.unitOrderAt and G.unitOrderAt[idx(dbl)]
    if not r.cast or not r.cast.confirmed then Duel.protect(r,me,dbl,ds,now) end
    if before==(G.unitOrderAt and G.unitOrderAt[idx(dbl)]) then protectMain(dbl,ds,me,now) end
  end
  return true
end

do
  local JUG = "npc_dota_hero_juggernaut"
  local MOD = "modifier_juggernaut_omnislash"

  local EDGE, TOL = 1, 0.5

  function Effects.watchJug(me,now,heroKey)
    G.omniReserve,G.omniHold,G.jugPresent=false,false,false
    if not on(ui.omniSave) or not alive(me) then
      G.jugTimes,G.jugLive,G.jugNames=nil,nil,nil
      return
    end
    local times,live=G.jugTimes or {},G.jugLive or {}
    G.jugTimes,G.jugLive=times,live
    Perf.clear(live)

    local names=G.jugNames or {}
    G.jugNames=names
    Perf.clear(names)
    local team=teamOf(me)
    if not team then return end
    for _,u in ipairs(Perf.members()) do
      local side=teamOf(u)
      local name=side and side~=team and Try(NPC.GetUnitName,u)
      if name then names[u]=name end
      if name==JUG
        and alive(u) and Try(NPC.IsIllusion,u)~=true then
        live[u]=true
        local p,at=Effects.lastPosition(u,now)
        local hp=pos(me)
        if p and hp and dist(p,hp)<=1800 then times[u]=math.max(times[u] or at,at) end
      end
    end
    for u,at in pairs(times) do

      if now<at or now-at>6 then
        times[u]=nil
      elseif not live[u] then
        local side=teamOf(u)
        if side and side~=team and not visible(u) and alive(u)
          and Try(NPC.GetUnitName,u)==JUG and Try(NPC.IsIllusion,u)~=true then
          live[u]=true
        else times[u]=nil end
      end
    end
    G.jugPresent=next(live)~=nil
    if G.jugPresent and Hero and Hero.GetLastMaphackPos and now>=(G.nextAllySample or -100) then
      G.nextAllySample=now+0.25
      for enemy,name in pairs(names) do
        if name~=JUG and alive(enemy) and (not visible(enemy) or G.mapPositions and G.mapPositions[idx(enemy)]) and Try(NPC.IsIllusion,enemy)~=true
          and not has(enemy,Spec.DOUBLE_MOD) then Effects.lastPosition(enemy,now) end
      end
    end
    G.omniReserve=heroKey and G.jugPresent and next(times)~=nil
  end

  local function slashing(j)
    return G.jugLive and G.jugLive[j] and has(j,MOD)
  end

  function Effects.omniHit(data)
    if not G.omniMain or type(data)~="table" or data.target~=G.omniMain or not data.source then return end
    if data.ability and Try(Ability.GetName,data.ability)~="juggernaut_omni_slash" then return end
    if Try(NPC.GetUnitName,data.source)==JUG then
      G.slashSource,G.slashAt=data.source,Try(GameRules.GetGameTime)
    end
  end

  local function attacker(me,hp,now,lost)
    local j=G.slashSource
    if j and G.slashAt and now>=G.slashAt and now-G.slashAt<=0.28 and slashing(j) then
      local jp=pos(j)
      if jp and dist(hp,jp)<=475 then return j,jp end
    end
    if not lost and not (NPC.GetAttackTarget or Entity.GetAttackTarget) then return end
    for enemy in pairs(G.jugLive) do
      if slashing(enemy) and visible(enemy) then
        local ep=pos(enemy)
        if ep then
          local d=dist(hp,ep)
          local target=apiAttackTarget(enemy)
          if (target==me and d<=475) or (not target and lost and d<=200) then return enemy,ep end
        end
      end
    end
  end

  local function allyNear(j,jp,now)
    local radius=math.max(100,math.min(3000,num(ui.omniRadius,1000)))
    local team=teamOf(j)
    for _,a in ipairs(Perf.list(Heroes,"heroes")) do
      if a~=j and teamOf(a)==team and alive(a)
        and Try(NPC.IsIllusion,a)~=true and not has(a,Spec.DOUBLE_MOD)
        and not hasState(a,MS().MODIFIER_STATE_OUT_OF_GAME) then
        local p=Effects.lastPosition(a,now)
        if p and dist(jp,p)<=radius then return true end
      end
    end
    return false
  end

  local function radius(mf)
    local r=tonumber(Try(Ability.GetLevelSpecialValueFor,mf,"radius"))
    return r and r>EDGE and r or Spec.FIELD_RADIUS
  end

  local function axis(hp,jp)
    local d=dist(hp,jp)
    if d<1 then return 1,0 end
    return (jp.x-hp.x)/d,(jp.y-hp.y)/d
  end

  local function inset(hp,jp,rad)
    local d=dist(hp,jp)
    if d<1 then return EDGE end
    return math.min(EDGE,math.max(0.125,d*d/(4*rad)))
  end

  local function tangent(caster,up,hp,dx,dy,offset,reach)
    local nx,ny=dy,-dx
    local a=Vector(hp.x+nx*offset,hp.y+ny*offset,hp.z)
    local b=Vector(hp.x-nx*offset,hp.y-ny*offset,hp.z)
    local da,db=dist(up,a),dist(up,b)
    if math.min(da,db)>reach then return end
    local ta=da<=reach and Try(NPC.GetTimeToFacePosition,caster,a)
    local tb=db<=reach and Try(NPC.GetTimeToFacePosition,caster,b)
    if db<=reach and (da>reach or (type(ta)=="number" and type(tb)=="number"
        and tb<ta-0.001) or (math.abs((ta or 0)-(tb or 0))<=0.001 and db<da-0.001)) then
      return -nx,-ny
    end
    return nx,ny
  end

  local function reuse(r,hp,jp,mf,now)
    local rad=radius(mf)
    local best,clear
    for _,f in ipairs(G.fields) do
      if f.confirmed and now>=f.at and now+0.3<f.at+f.lasts then
        local d=dist(hp,f.pos)
        local gap=dist(jp,f.pos)-rad
        if math.abs(d-(rad-EDGE))<=18 and (not best or gap>clear) then best,clear=f,gap end
      end
    end
    if not best then return end
    local dx,dy=axis(best.pos,hp)
    local goal=Vector(best.pos.x+dx*(rad-EDGE),best.pos.y+dy*(rad-EDGE),hp.z)
    local opposite=Vector(goal.x+dx*(rad-EDGE),goal.y+dy*(rad-EDGE),hp.z)
    for _,f in ipairs(G.fields) do
      if f~=best and f.confirmed and now>=f.at and now+0.3<f.at+f.lasts
        and dist(opposite,f.pos)<=18 and dist(f.pos,best.pos)<2*rad then
        local mid=Vector((best.pos.x+f.pos.x)/2,(best.pos.y+f.pos.y)/2,hp.z)
        if dist(mid,hp)<=18 then r.second,goal=f,mid break end
      end
    end
    local other=Vector(2*hp.x-jp.x,2*hp.y-jp.y,hp.z)
    if r.second or r.pair or (clear>0 and dist(best.pos,other)>rad) then
      r.first,r.center,r.dx,r.dy,r.sign,r.margin=best,goal,dx,dy,-1,EDGE
    end
  end

  local function place(r,u,s,mf,now,slot,sign)
    local offset=radius(mf)-(r.margin or EDGE)
    local c=r.center
    local p=Vector(c.x+sign*r.dx*offset,c.y+sign*r.dy*offset,c.z)
    local up=pos(u)
    if not up or dist(up,p)>ClosePair.range(u,mf) then return false end
    if not ClosePair.castField(u,s,p,"magnetic field (Omnislash)",now) then return false end
    local f=s.pending.field
    r[slot],s.pending.freeAt=f,nil
    s.pending.onRefuse=function()
      if r[slot]==f then r[slot]=nil end
    end
    return true
  end

  local function summon(r,me,hs,dbl,now,hp,dx,dy,mf)
    if r.triedR or G.summon or hasState(me,MS().MODIFIER_STATE_SILENCED)
      or now<math.max(D.saveUntil or -100,D.hookLease or -100) then return false end
    local td=Try(NPC.GetAbility,me,"arc_warden_tempest_double")
    if not td or (Try(Ability.GetLevel,td) or 1)<1 or not usable(me,hs,td,now) then return false end
    local mana=Try(NPC.GetMana,me)
    local cost=(Try(Ability.GetManaCost,td) or 0)+(not r.first and Try(Ability.GetManaCost,mf) or 0)
    if mana and mana<cost then return false end
    local reach=Try(Ability.GetCastRange,td) or 700

    local d=math.min(675,math.max(0,(reach>0 and reach or 700)-12))
    local nx,ny=tangent(me,hp,hp,dx,dy,d,d+1)
    if not nx then return false end
    local p=Vector(hp.x+nx*d,hp.y+ny*d,hp.z)
    if GridNav and Try(GridNav.IsTraversable,p)==false then
      p=Vector(hp.x-nx*d,hp.y-ny*d,hp.z)
      if Try(GridNav.IsTraversable,p)==false then p=hp end
    end
    if not send(me,hs,td,"tempest double (Omnislash)",nil,p,now) then return false end
    r.triedR=true
    local q={old=dbl,born=D.bornAt,point=p,at=now,cast=hs.pending}
    G.summon,G.doubleAt=q,-100
    q.cast.freeAt=nil
    q.cast.onRefuse=function() q.failed=true end
    q.cast.onConfirm=function() G.doubleAt=-100 end
    return true
  end

  local function stay(r,me,hs,hp,now)
    local delta=dist(r.center,hp)
    if hasState(me,MS().MODIFIER_STATE_ROOTED) then return end
    local kind=delta>math.min(TOL,(r.margin or EDGE)*0.5) and ORDER.move or ORDER.hold
    if kind==ORDER.move and GridNav and Try(GridNav.IsTraversableFromTo,hp,r.center,true)==false then return end
    if kind==r.kind and (now-r.last<0.18 or (kind==ORDER.hold and Try(NPC.IsRunning,me)~=true)) then return end
    if not ready(me,hs,now) then return end
    local ok=direct(me,kind,nil,r.center,nil)
    if not ok and kind==ORDER.move then
      ok=OrderControl.orderCall(me,NPC.MoveTo,me,r.center,false,false,false,false,"arcw_lua")
    elseif not ok then
      local player=Try(Players.GetLocal)
      ok=player and OrderControl.orderCall(me,Player.HoldPosition,player,me,false,false,false,"arcw_lua")
    end
    if ok then
      r.kind,r.last=kind,now
      hs.attackSentAt,hs.nextOrder=nil,now
    end
  end

  function Effects.omniTick(me,hs,dbl,ds,now,spawning)
    if not G.jugPresent then
      G.omniMain,G.omni,G.slashSource,G.slashAt,G.omniHP=nil,nil,nil,nil,nil
      return false
    end
    local sample=hs.hp[hs.hp.last]
    local life=sample and sample.hp
    local lost=G.omniMain==me and life and G.omniHP and life<G.omniHP
    G.omniMain,G.omniHP=me,life
    local hp,r=pos(me),G.omni
    local jp=r and pos(r.jug)
    if r and (r.main~=me or not slashing(r.jug)) then
      G.omni,G.slashSource,r=nil,nil,nil
      hs.attackSentAt=nil
    end
    if not hp then return r~=nil and r.locked==true end
    if not r then
      local j,p=attacker(me,hp,now,lost)
      if not j then return false end
      jp=p
      r={main=me,jug=j,at=now}
      G.omni=r
    end

    local nearby=jp and dist(hp,jp)<=500
    if not nearby and not (r.locked or r.first or r.second or r.triedR) then return false end
    if nearby and not r.pair and allyNear(r.jug,jp,now) then r.pair=true end
    r.lease=false
    pendingBusy(hs,now)
    if r.second and not r.second.confirmed then
      if ds and r.body==dbl and r.birth==D.bornAt then pendingBusy(ds,now)
      else r.second=nil end
    end
    if (r.first and r.first.confirmed) or (r.second and r.second.confirmed) then r.locked=true end
    if r.first and now>=r.first.at+r.first.lasts then r.first=nil end
    if r.second and now>=r.second.at+r.second.lasts then r.second=nil end
    if r.locked and (not nearby or (not r.first and not r.second) or dist(hp,r.center)>120) then
      stay(r,me,hs,hp,now)
      return true
    end
    if not nearby then return r.first~=nil or r.second~=nil or (r.triedR and spawning) or false end
    local mf=Try(NPC.GetAbility,me,Spec.FIELD)
    if not mf or (Try(Ability.GetLevel,mf) or 1)<1 then
      if r.locked then stay(r,me,hs,hp,now) end
      return r.locked==true
    end
    if not r.first and not r.second then reuse(r,hp,jp,mf,now) end
    local dx,dy=axis(hp,jp)
    if dist(hp,jp)<1 then
      local f=Try(Entity.GetForwardPosition,r.jug,100)
      if f and dist(jp,f)>1 then dx,dy=axis(jp,f)
      elseif r.jumpX then dx,dy=r.jumpX,r.jumpY end
    end
    r.jumpX,r.jumpY=dx,dy

    if not r.first and not r.second then r.margin=nil end
    local needMain=not r.first and (not r.second or r.pair)
    local mainW=needMain and ClosePair.fieldReady(me,hs,now)
    local backup=not r.first and not r.second and not mainW and not inFlight(hs,Spec.FIELD)
    local wantClone=not r.second and (r.pair or backup)
    local free=not spawning and now>=math.max(D.hookLease or -100,D.saveUntil or -100)
    local dp=wantClone and dbl and pos(dbl)
    local df=dp and Try(NPC.GetAbility,dbl,Spec.FIELD)
    local near,replace,nx,ny=false,true
    if df then
      local reach,rad=ClosePair.range(dbl,df),radius(df)
      local offset=rad-(backup and inset(hp,jp,rad) or r.margin or EDGE)
      if r.first then
        local p=Vector(r.center.x-r.sign*r.dx*offset,r.center.y-r.sign*r.dy*offset,r.center.z)
        near=dist(dp,p)<=reach
      elseif backup then
        nx,ny=tangent(dbl,dp,hp,dx,dy,offset,reach)
        near=nx~=nil
      else
        local a=Vector(hp.x+dx*offset,hp.y+dy*offset,hp.z)
        local b=Vector(hp.x-dx*offset,hp.y-dy*offset,hp.z)
        near=math.min(dist(dp,a),dist(dp,b))<=reach
      end
      replace=not near or (Try(Ability.GetCooldown,df) or 0)>1
    end
    if wantClone and replace and free and not r.triedR and ready(me,hs,now)
      and summon(r,me,hs,dbl,now,hp,dx,dy,mf) then
      G.pair,G.closeZone=nil,nil
      r.lease=true
      return true
    end

    local cloneW=wantClone and near and free and ds and ClosePair.fieldReady(dbl,ds,now)
    if not r.first and not r.second then
      r.center,r.sign,r.margin=hp,-1,EDGE
      if mainW and r.pair and (cloneW or spawning) then

        r.dx,r.dy=dx,dy
        if near and df then
          local plus=Vector(hp.x+dx*(radius(df)-EDGE),hp.y+dy*(radius(df)-EDGE),hp.z)
          if dist(dp,plus)>ClosePair.range(dbl,df) then r.sign=1 end
        end
      elseif mainW then
        local rad=radius(mf)
        r.margin=inset(hp,jp,rad)
        local x,y=tangent(me,hp,hp,dx,dy,rad-r.margin,ClosePair.range(me,mf))
        if not x then return false end
        r.dx,r.dy=-x,-y
      elseif nx then
        r.dx,r.dy,r.margin=nx,ny,inset(hp,jp,radius(df))
      else
        return r.triedR and spawning or false
      end
    end
    if mainW and ready(me,hs,now) then place(r,me,hs,mf,now,"first",r.sign) end
    if cloneW and ready(dbl,ds,now) then
      if place(r,dbl,ds,df,now,"second",-r.sign) then r.body,r.birth=dbl,D.bornAt end
    end
    r.lease=(r.second and not r.second.confirmed) or
      (wantClone and not r.second and near and free and cloneW~=nil and cloneW~=false) or false
    if not r.first and not r.second then return r.lease or (r.triedR and spawning) or false end
    G.pair,G.closeZone=nil,nil

    if (r.first and r.first.confirmed) or (r.second and not r.first) then stay(r,me,hs,hp,now) end
    return true
  end
end

local function trackDouble(me, dbl, now)
  if dbl then
    local m = Try(NPC.GetModifier, dbl, Spec.DOUBLE_MOD)
    local born = m and Try(Modifier.GetCreationTime, m)
    local valid = type(born) == "number" and born <= now and born >= 0
    if not D.had or D.actor ~= dbl or (valid and born ~= D.bornAt) then
      local td = Try(NPC.GetAbility, me, "arc_warden_tempest_double")
      if D.actor then U[idx(D.actor)] = nil end
      Perf.doubleBag={}
      D.actor = dbl
      D.bornAt = valid and born or now
      U[idx(dbl)] = nil
      D.manual=nil
      D.hookLease = -100
      D.lasts = (td and Try(Ability.GetLevelSpecialValueFor, td, "duration")) or 18
      if type(D.lasts) ~= "number" or D.lasts <= 0 then D.lasts = 18 end
    end
    D.life, D.had = lifeLeft(dbl, now), true
    return
  end
  if D.had then
    if D.life and D.life > 1 then Note("double killed with %.1f s of its life left", D.life) end
    if D.actor then U[idx(D.actor)] = nil end
    D.actor = nil
    D.had, D.bornAt = false, nil
  end
end

local Nightmare={near=150}

function Nightmare.release(dbl,now)
  local r=G.nightmare
  G.nightmare=nil
  if not r or not r.walk or not r.stamp or not alive(r.actor) or not G.unitOrderAt
    or G.unitOrderAt[idx(r.actor)]~=r.stamp or not canAct(r.actor) or has(r.actor,"modifier_bane_nightmare") then return end
  if r.image then
    if Try(NPC.IsIllusion,r.actor)~=true or now<(G.imageManual[idx(r.actor)] or 0) then return end
  elseif r.actor~=dbl or r.birth~=D.bornAt then return end
  if not OrderControl.canSend(idx(r.actor),now) then
    r.stopBy=r.stopBy or now+0.2
    if now<r.stopBy then G.nightmare=r end
    return
  end
  local player=Try(Players.GetLocal)
  if player and not direct(r.actor,ORDER.hold,nil,pos(r.actor),nil) then
    OrderControl.orderCall(r.actor,Player.HoldPosition,player,r.actor,false,false,false,"arcw_lua")
  end
end

function Nightmare.images(me,dbl,mp,now)
  local cache=G.nightmareImages
  if cache and cache.me==me and now<cache.refresh then return cache.units end
  local units={}
  G.nightmareImages={me=me,refresh=now+0.10,units=units}
  local player=Try(Players.GetLocal)
  local pid=player and Try(Player.GetPlayerID,player)
  local team=teamOf(me)
  if not player or not team then return units end
  for _,u in ipairs(Try(NPCs.InRadius,mp,5000,team,Enum.TeamType.TEAM_FRIEND,false,true) or Perf.empty) do
    if u~=me and u~=dbl and alive(u) and teamOf(u)==team and Try(NPC.IsIllusion,u)==true
      and Try(NPC.GetUnitName,u)==Spec.ARC and not has(u,Spec.DOUBLE_MOD) then
      local owner=Try(NPC.GetOwnerNPC,u)
      local owned=owner==me or (dbl and owner==dbl) or Try(Entity.OwnedBy,u,me)==true
      local control=pid~=nil and Try(NPC.IsControllableByPlayer,u,pid)
      if (control==true and (not owner or owned)) or (owned and (pid==nil or control==nil)) then
        units[#units+1]=u
      end
    end
  end
  return units
end

function Nightmare.candidate(me,mp,u,image,now,remaining)
  if not alive(u) or u==me or teamOf(u)~=teamOf(me) or not canAct(u)
    or hasState(u,MS().MODIFIER_STATE_DISARMED) or has(u,"modifier_bane_nightmare") then return end
  local life=D.life or math.huge
  if image then
    if now<(G.imageManual[idx(u)] or 0) then return end
    life=math.huge
    local illusion=Try(NPC.GetModifier,u,"modifier_illusion")
    local kill=Try(NPC.GetModifier,u,"modifier_kill")
    local a=illusion and Try(Modifier.GetDieTime,illusion)
    local b=kill and Try(Modifier.GetDieTime,kill)
    if type(a)=="number" and a>0 then life=a-now end
    if type(b)=="number" and b>0 then life=math.min(life,b-now) end
  end
  local p=pos(u)
  if not p then return end
  local distance=dist(p,mp)
  local gap=math.max(0,distance-attackRange(u)-hulls(u,me))
  local turn=math.max(0,Try(NPC.GetTimeToFacePosition,u,mp) or 0)
  local eta=turn
  if gap>0 then
    local speed=Try(NPC.GetMoveSpeed,u)
    if not speed or speed<=0 or hasState(u,MS().MODIFIER_STATE_ROOTED) then return end
    eta=eta+gap/speed
  end
  local deadline=math.min(remaining,life)
  if eta>=deadline then return end
  local margin=deadline-eta
  local safe=margin>=math.max(0.1,Try(NPC.GetAttackAnimPoint,u) or 0.3)
  return {actor=u,image=image,point=p,distance=distance,gap=gap,turn=turn,eta=eta,safe=safe}
end

function Nightmare.pick(me,dbl,mp,now,remaining)
  local clone=Nightmare.candidate(me,mp,dbl,false,now,remaining)
  local best
  for _,u in ipairs(Nightmare.images(me,dbl,mp,now)) do
    local c=Nightmare.candidate(me,mp,u,true,now,remaining)
    if c and (not best or (c.safe and not best.safe) or (c.safe==best.safe and
      (c.eta<best.eta or (c.eta==best.eta and c.distance<best.distance)))) then best=c end
  end
  if not clone then return best end
  if not best then return clone end
  if best.safe~=clone.safe then return best.safe and best or clone end
  if not best.safe and best.eta>clone.eta then return clone end
  if (best.gap==0 and clone.gap==0) or best.distance<=clone.distance+Nightmare.near or best.eta<clone.eta then
    return best
  end
  return clone
end

function Nightmare.tick(me,dbl,now,spawning)
  local mod=on(ui.nightmareSave) and alive(me) and Try(NPC.GetModifier,me,"modifier_bane_nightmare")
  if not mod then
    if G.nightmare then Nightmare.release(dbl,now) end
    G.nightmareImages=nil
    return false
  end
  local caster=Try(Modifier.GetCaster,mod)
  local st=MS()
  local mp=pos(me)
  if not mp or (caster and teamOf(caster)==teamOf(me)) or hasState(me,st.MODIFIER_STATE_OUT_OF_GAME) then
    Nightmare.release(dbl,now)
    return false
  end
  local die=Try(Modifier.GetDieTime,mod)
  local remaining=type(die)=="number" and die>0 and die-now or math.huge
  local r=G.nightmare
  if r and not r.stopBy and r.nextHit and now<r.nextHit and alive(r.actor) and canAct(r.actor)
    and not hasState(r.actor,st.MODIFIER_STATE_DISARMED) and (r.image or (r.actor==dbl and r.birth==D.bornAt)) then
    return not r.image
  end
  local c=Nightmare.pick(me,not spawning and dbl or nil,mp,now,remaining)
  if not c then
    if r then Nightmare.release(dbl,now) end
    return false
  end
  local u=c.actor
  if not r or r.actor~=u or not c.image and r.birth~=D.bornAt or r.stopBy then
    if r and r.actor~=u then Nightmare.release(dbl,now) end
    r={actor=u,birth=D.bornAt,image=c.image}
    G.nightmare=r
  end
  r.goal=mp
  local clone=not c.image
  if clone then
    G.arrival,G.pair,G.closeZone=nil,nil,nil
    if not ready(u,unitState(u),now) then return true end
  elseif not OrderControl.canSend(idx(u),now) then return false end
  local sent
  if c.gap>0 then
    if r.nextMove and now<r.nextMove then return clone end
    local point=toward(c.point,mp,math.min(c.distance,c.gap+120))
    r.nextMove=now+0.25
    sent=direct(u,ORDER.move,nil,point,nil) or OrderControl.orderCall(u,NPC.MoveTo,u,point,false,false,false,false,"arcw_lua")
    if sent then r.walk=true end
  else
    if hasState(me,st.MODIFIER_STATE_INVULNERABLE) or hasState(me,st.MODIFIER_STATE_ATTACK_IMMUNE)
      or has(me,"modifier_bane_nightmare_invulnerable") or (st.MODIFIER_STATE_UNTARGETABLE and hasState(me,st.MODIFIER_STATE_UNTARGETABLE)) then return clone end
    local player=Try(Players.GetLocal)
    if not player then return clone end
    sent=OrderControl.attackOrder(player,u,me)
    r.nextHit=now+(sent and math.max(0.45,c.turn+(Try(NPC.GetAttackAnimPoint,u) or 0.3)+0.15) or 0.12)
    if sent then
      r.walk=false
      Note("Nightmare: %s attack issued",clone and "Double" or "illusion")
    end
  end
  if sent then
    r.stamp=G.unitOrderAt[idx(u)]
    if clone then
      local s=unitState(u)
      s.attackSentAt,s.attackTarget=nil,nil
    else G.unitAttack[idx(u)]=nil end
  end
  return clone
end


local function freshFight()
  G.arrival=nil
  for _,q in pairs(G.fights) do
    q.hexStepAt,q.hexFollow,q.silenceOffer=nil,nil,nil
  end
  G.lastFieldAt = -100
  G.pair, G.cand, G.unitAttack = nil, nil, {}
  for _, state in pairs(U) do

    state.attackSentAt, state.lastFluxAt, state.lastSparkAt = nil, -100, -100
  end
end

local defense = (function()

local roster={allies={},pudges={}}
local function classify(me,channel,hook)
  local allies,pudges=roster.allies,roster.pudges
  Perf.clear(allies)
  Perf.clear(pudges)
  if not (channel or hook) then return end
  local team=teamOf(me)
  for _,u in ipairs(Perf.members()) do
    if teamOf(u)==team then
      if channel and alive(u) and Try(NPC.GetModifier,u,"modifier_pudge_dismember")
        and Try(NPC.IsIllusion,u)~=true then allies[#allies+1]=u end
    elseif hook then
      local name=(G.jugNames and G.jugNames[u]) or Try(NPC.GetUnitName,u)
      if name=="npc_dota_hero_pudge" then pudges[#pudges+1]=u end
    end
  end
end

local HOOK_SPEED, HOOK_RANGE, HOOK_RADIUS, HOOK_CP = 1600, 1300, 100, 0.3
local SUMMON_LEAD, DOUBLE_HULL, SPARE, TICK, ECHO_GUESS, TD_CP = 130, 24, 0.05, 1 / 30, 0.10, 0.15

local MOVE_SLACK, INTERCEPT_MARGIN, LEASE_TAIL, LEASE_MAX = 0.12, 0.08, 0.12, 1.4

local H = { phaseSeen = {}, flying = {}, handledAt = nil, saidAt = nil, waitAt = nil, clock = 0 }

local function echoBest()
  local now = Try(GameRules.GetGameTime) or 0
  local list = {}
  for i = 1, math.min(ECHO.n, 8) do
    local e = ECHO[i]
    if type(e) == "table" and now - e.at < 120 then list[#list + 1] = e.v end
  end
  local rtt = 2 * math.min(0.3, math.max(0, Perf.avg(Enum.Flow.FLOW_OUTGOING) or 0))
  if #list == 0 then return ECHO_GUESS + rtt end
  table.sort(list)
  return math.max(list[math.floor(#list / 2) + 1], rtt)
end

local function lineOf(h, p)
  local ux, uy = math.cos(h.dir), math.sin(h.dir)
  local dx, dy = p.x - h.origin.x, p.y - h.origin.y
  return dx * ux + dy * uy, math.abs(-dx * uy + dy * ux), ux, uy
end

local function turnTime(u, p)
  local off = facingOff(u, p)
  return off == 9 and 0.1 or 0.03 * off / 0.7
end

local function blockPoint(h, hero, now)
  local along, side, ux, uy = lineOf(h, hero)
  if along < 80 or along > h.range + 100 or side > h.radius + 24 + 20 then return nil end
  local s = along - math.max(120, math.min(250, 0.45 * along))
  if s < 60 or h.launchAt + s / h.speed - now < 0.03 then return nil end
  return Vector(h.origin.x + ux * s, h.origin.y + uy * s, hero.z)
end

local function interceptPlan(h, hero, dp, ms, dbl, life, now)
  if life == nil or life <= 0 or ms <= 0 or ms > 1000 then return nil end
  local goal = blockPoint(h, hero, now)
  if goal == nil then return nil end
  local d = dist(dp, goal)
  local arrive = d <= 16 and now or now + math.max(MOVE_SLACK, echoBest()) + turnTime(dbl, goal) + d / ms
  local tip = h.launchAt + math.max(0, (lineOf(h, goal)) - h.radius - DOUBLE_HULL) / h.speed
  local deadline = tip + LEASE_TAIL
  if tip - arrive < INTERCEPT_MARGIN or deadline <= now or deadline - now > LEASE_MAX or life <= deadline - now then
    return nil
  end
  return { goal = goal, deadline = deadline, margin = tip - arrive, d = d }
end

local function summonPlan(h, hero, now, delay, lead)
  local along, side, ux, uy = lineOf(h, hero)
  if along < 80 or along > h.range + 100 or side > h.radius + DOUBLE_HULL + 20 then return nil end
  local s = along - lead
  if s < 60 then return nil end
  local touch = math.max(0, s - h.radius - DOUBLE_HULL)
  local p = { point = Vector(h.origin.x + ux * s, h.origin.y + uy * s, hero.z), hitAt = h.launchAt + touch / h.speed,
              spawnAt = now + delay }
  p.sendIn = p.hitAt - SPARE - p.spawnAt
  if p.hitAt - p.spawnAt < 0.5 * SPARE then return nil end
  return p
end

local function tdReady(me, hs, now)
  local td = Try(NPC.GetAbility, me, "arc_warden_tempest_double")
  if td == nil or (Try(Ability.GetLevel, td) or 0) <= 0 or not ready(me, hs, now)
    or not usable(me, hs, td, now) then return nil end
  if hasState(me, MS().MODIFIER_STATE_SILENCED) or hasState(me, MS().MODIFIER_STATE_STUNNED)
    or hasState(me, MS().MODIFIER_STATE_HEXED) then return nil end
  return td
end
local function sayOnce(S, key, fmt, ...)
  if S.saidAt == key then return end
  S.saidAt = key
  Note(fmt, ...)
end

local function saveBusy(owner, key, enemy, now)
  return now < (D.saveUntil or -100) and (D.saveOwner ~= owner or D.saveKey ~= key or D.saveEnemy ~= enemy)
end
local function saveTake(owner, key, enemy, untilT)
  D.saveUntil, D.saveOwner, D.saveKey, D.saveEnemy = untilT, owner, key, enemy
end

local function summon(me, hs, h, now, lead, S, what, victimPos)
  local mp = pos(me)
  local echo = echoBest()
  local plan = summonPlan(h, victimPos or mp, now, echo + TD_CP + TICK, lead)
  if plan == nil then
    local along, side = lineOf(h, mp)
    if S == H and side < 144 and along > 0 and along < 1400 then sayOnce(S, h.key, "%s on us: too late for the double", what) end
    return
  end
  local turn = turnTime(me, plan.point)
  plan = summonPlan(h, victimPos or mp, now, echo + turn + TD_CP + TICK, lead)
  if plan == nil then sayOnce(S, h.key, "%s on us: too late for the double after turning (%.2f s)", what, turn) return end
  local td = tdReady(me, hs, now)
  if td == nil then sayOnce(S, h.key, "%s on us: Tempest Double not ready", what) return end
  local range = (Try(Ability.GetCastRange, td) or 700) + castBonus(me)
  if dist(mp, plan.point) > range then return end
  if saveBusy(S, h.key, h.enemy, now) then sayOnce(S, h.key, "%s on us: the double is on another save", what) return end
  if plan.sendIn > 0 then
    if S.waitAt ~= h.key then
      S.waitAt = h.key
      Note("%s on us: R waits %.2f s (hit on the double in %.2f s, echo %.3f, turn %.2f)", what, plan.sendIn,
           plan.hitAt - now, echo, turn)
    end
    return
  end
  if send(me, hs, td, "tempest double (" .. what .. " save)", nil, plan.point, now) then
    hs.pending.freeAt = nil
    hs.pending.onConfirm = function() S.handledAt, S.handledEnemy = h.key, h.enemy end
    hs.pending.onRefuse = function() if D.saveOwner == S and D.saveKey == h.key and D.saveEnemy == h.enemy then D.saveUntil = now end end
    saveTake(S, h.key, h.enemy, plan.hitAt + 0.3)
    hs.nextOrder = math.max(hs.nextOrder, now + 0.3)
    Note("%s on us: R now, the double %d in front, due %.3f before the hit (echo %.3f, turn %.2f, %.2f s more)", what,
         math.floor(dist(plan.point, mp)), plan.hitAt - plan.spawnAt, echo, turn, plan.hitAt - now)
  end
end

local function doubleFree(dbl, ds, now)
  if dbl == nil or ds == nil or not alive(dbl) or D.bornAt == nil or now < D.hookLease then
    return false
  end
  return now >= ds.nextOrder and not pendingBusy(ds, now) and #ds.inflight == 0 and canAct(dbl)
    and not hasState(dbl, MS().MODIFIER_STATE_ROOTED) and not castingAt(dbl)
end

local function wayOpen(a, b) return dist(a, b) <= 1 or Try(function() return GridNav.IsTraversableFromTo(a, b, true) end) ~= false end

local function facing(e)
  local ep, f = pos(e), Try(Entity.GetForwardPosition, e, 100)
  if ep == nil or f == nil then return nil end
  return atan2(f.y - ep.y, f.x - ep.x), ep
end

local function lineEntry(h, p, hull)
  local along, side = lineOf(h,p)
  local radius = h.radius + hull
  if side > radius then return nil end
  return along - math.sqrt(math.max(0,radius*radius-side*side))
end

local function lineVictim(h, now, me, dbl)
  local best, at, entryBest = nil, nil, math.huge
  for _, u in ipairs(Perf.list(Heroes,"heroes")) do
    if alive(u) and u ~= dbl and teamOf(u) == teamOf(me) and Try(NPC.IsIllusion, u) == false
      and not has(u, Spec.DOUBLE_MOD) and targetable(u) and pos(u) then
      local entry = lineEntry(h,pos(u),Try(NPC.GetHullRadius,u) or DOUBLE_HULL)
      if entry and entry >= 0 and entry <= h.range and h.launchAt + entry / h.speed > now
        and (entry < entryBest or (entry == entryBest and u == me)) then best,at,entryBest=u,pos(u),entry end
    end
  end
  return best, at
end
local function earlierBlocker(h, point, me, dbl, now)
  local entryLimit = lineEntry(h,point,DOUBLE_HULL)
  if not entryLimit then return false end
  for _, u in ipairs(Perf.list(NPCs,"npcs")) do
    local up = u ~= dbl and alive(u) and pos(u)
    if up
      and Try(NPC.IsStructure, u) ~= true and Try(NPC.GetUnitName, u) ~= "npc_dota_roshan" then
      local hero = Try(NPC.IsHero, u) == true
      local illusion = Try(NPC.IsIllusion, u) == true
      local creep = Try(NPC.IsLaneCreep, u) == true or (Try(NPC.IsCreep, u) == true and Try(NPC.IsAncient, u) == false)
      local genuine = has(u,Spec.DOUBLE_MOD)
      local valid = h.kind == "sharpshooter" and (genuine or hero and not illusion)
        or h.kind ~= "sharpshooter" and (hero or illusion or creep)
      if valid then
        local entry = lineEntry(h,up,Try(NPC.GetHullRadius,u) or DOUBLE_HULL)
        if entry and entryLimit and entry > 0 and entry < entryLimit
          and h.launchAt + entry / h.speed > now then return true end
      end
    end
  end
  return false
end
local function releaseLine(S, now, key, enemy)
  if S.walkKey == key and S.walkEnemy == enemy then
    S.walkKey, S.walkEnemy, S.walkActor, S.walkBirth = nil,nil,nil,nil
  end
  if D.saveOwner == S and D.saveKey == key and D.saveEnemy == enemy then
    D.saveUntil, D.hookLease = now, now
  end
end
local function answerLine(S, h, me, hs, dbl, ds, now, what)
  if S.handledAt == h.key and S.handledEnemy == h.enemy then return end
  local victim, vp = lineVictim(h, now, me, dbl)
  if not victim then releaseLine(S, now, h.key, h.enemy) return end
  if victim ~= me and (has(me,"modifier_pudge_dismember")
    or has(me,"modifier_legion_commander_duel")) then releaseLine(S,now,h.key,h.enemy) return end
  local ownWalk = S.walkKey == h.key and S.walkEnemy == h.enemy and S.walkActor == dbl
    and S.walkBirth == D.bornAt and now < D.hookLease
  local movable = dbl and ds and alive(dbl) and now >= ds.nextOrder and canAct(dbl)
    and not hasState(dbl,MS().MODIFIER_STATE_ROOTED) and not castingAt(dbl)
    and not pendingBusy(ds,now) and #ds.inflight == 0
  if (ownWalk and movable or doubleFree(dbl,ds,now)) and not saveBusy(S,h.key,h.enemy,now) then
    local dp = pos(dbl)
    local plan = dp and interceptPlan(h,vp,dp,Try(NPC.GetMoveSpeed,dbl) or 0,dbl,lifeLeft(dbl,now),now)
    if plan and wayOpen(dp,plan.goal) and not earlierBlocker(h,plan.goal,me,dbl,now) then
      if not ownWalk or not S.walkGoal or dist(plan.goal,S.walkGoal)>40 then
        if not (direct(dbl,ORDER.move,nil,plan.goal,nil) or OrderControl.orderCall(dbl, NPC.MoveTo,dbl,plan.goal,false,false,false,false,"arcw_lua")) then return end
    ds.attackSentAt=nil
      end
      S.walkKey,S.walkEnemy,S.walkActor,S.walkBirth,S.walkGoal=h.key,h.enemy,dbl,D.bornAt,plan.goal
      D.hookLease=plan.deadline
      saveTake(S,h.key,h.enemy,plan.deadline)
      return
    end
  end
  if ownWalk then releaseLine(S,now,h.key,h.enemy) end
  local rPoint = summonPlan(h,vp,now,0,SUMMON_LEAD)
  if rPoint and not earlierBlocker(h,rPoint.point,me,nil,now) then
    summon(me,hs,h,now,SUMMON_LEAD,S,what,vp)
  end
end

local function hookTick(me, hs, dbl, ds, now)
  for _, e in ipairs(roster.pudges) do
    if alive(e) and Try(NPC.IsIllusion,e)~=true then
      local i = idx(e)
      local hook = Try(NPC.GetAbility, e, "pudge_meat_hook")
      local phase = hook ~= nil and Try(Ability.IsInAbilityPhase, hook) == true
      local fly = H.flying[i]

      local cd = hook and Try(Ability.GetCooldown, hook) or 0
      if not phase and (fly == nil or (not fly.seen and cd <= 0) or now > fly.launchAt + fly.range / fly.speed + 0.1) then
        H.phaseSeen[i], H.flying[i] = nil, nil
      else
        H.phaseSeen[i] = H.phaseSeen[i] or now
        local key, h = H.phaseSeen[i], fly
        if phase then
          local dir, ep = facing(e)
          if dir then

            local cs = Try(Ability.GetCastStartTime, hook)
            local since = (type(cs) == "number" and cs > 0 and now - cs >= 0 and now - cs < 0.35) and now - cs or now - key
            h = { origin = ep, dir = dir, launchAt = now + HOOK_CP - since, speed = HOOK_SPEED, range = HOOK_RANGE,
                  radius = HOOK_RADIUS, key = key, enemy = i }
            H.flying[i] = h
          else
            h = nil
          end
        end
        if h then answerLine(H,h,me,hs,dbl,ds,now,"meat hook") end
      end
    end
  end
end

local SH = { shots = {} }
local function sharpEvent(data, me, now)
  local name = data.fullName
  if name ~= "particles/units/heroes/hero_hoodwink/hoodwink_sharpshooter_projectile.vpcf"
    and name ~= "particles/units/heroes/hero_hoodwink/hoodwink_sharpshooter_projectile.vpcf_c" then return false end
  local src, o, v = data.source, data.origin, data.velocity
  local function finite(x) return type(x)=="number" and x==x and x>-math.huge and x<math.huge end
  if not src or not alive(src) or idx(src)<=0 or Try(NPC.IsIllusion,src)~=false
    or (teamOf(src)~=2 and teamOf(src)~=3) or teamOf(src)==teamOf(me)
    or Try(NPC.GetUnitName,src)~="npc_dota_hero_hoodwink" or not o or not v
    or not finite(o.x) or not finite(o.y) or not finite(o.z) or not finite(v.x) or not finite(v.y) or not finite(v.z)
    or not finite(data.handle) or data.handle<0 or data.handle%1~=0
    or not finite(data.distance) or data.distance<=0 or data.distance>3001 then return false end
  local speed=math.sqrt(v.x*v.x+v.y*v.y)
  if math.abs(speed-2200)>1 and math.abs(speed-2750)>1 then return false end
  if data.acceleration and (not finite(data.acceleration.x) or not finite(data.acceleration.y)
    or math.abs(data.acceleration.x)+math.abs(data.acceleration.y)>1) then return false end
  if SH.shots[data.handle] then
    local old=SH.shots[data.handle];releaseLine(old,now,old.key,old.enemy)
  end
  SH.shots[data.handle]={kind="sharpshooter",origin=Vector(o.x,o.y,o.z),dir=atan2(v.y,v.x),speed=speed,
    range=data.distance,radius=125,key=data.handle,enemy=idx(src),source=src,context=G,
    created=now,launchAt=now,expires=now+data.distance/speed+.2}
  return true
end
local function sharpTick(me,hs,dbl,ds,now)
  for handle,h in pairs(SH.shots) do
    if not on(ui.sharpSave) or h.context~=G or now<h.created or now>=h.expires
      or idx(h.source)~=h.enemy or teamOf(h.source)==teamOf(me) then
      releaseLine(h,now,h.key,h.enemy);SH.shots[handle]=nil
    else answerLine(h,h,me,hs,dbl,ds,now,"Sharpshooter") end
  end
end
function Script.OnLinearProjectileDestroy(data)
  if type(data)~="table" then return end
  local h=SH.shots[data.handle]
  if h then releaseLine(h,Try(GameRules.GetGameTime) or h.expires,h.key,h.enemy);SH.shots[data.handle]=nil end
end

function Script.OnLinearProjectileCreate(data)
  Try(function()
    if type(data) ~= "table" or not on(ui.enabled) then return end
    local me = Try(Heroes.GetLocal)
    if me == nil or Try(NPC.GetUnitName, me) ~= Spec.ARC then return end
    if on(ui.sharpSave) and sharpEvent(data,me,Try(GameRules.GetGameTime) or 0) then return end
    if not on(ui.hookSave) then return end
    local src, n = data.source, string.lower(tostring(data.fullName or data.name or ""))
    if type(src) == "userdata" or type(src) == "table" then
      if Try(NPC.GetUnitName, src) ~= "npc_dota_hero_pudge" then return end
    elseif not n:find("hook", 1, true) then
      return
    else
      src = nil
    end
    local o, v = data.origin, data.velocity
    if o == nil or v == nil or type(v.x) ~= "number" or type(v.y) ~= "number" or type(o.x) ~= "number"
      or type(o.y) ~= "number" or (math.abs(v.x) < 10 and math.abs(v.y) < 10) then return end
    if src == nil then
      local bd = math.huge
      for _, e in ipairs(Perf.list(Heroes,"heroes")) do
        local ep = pos(e)
        if ep and Try(NPC.GetUnitName, e) == "npc_dota_hero_pudge" and dist(ep, o) < bd then src, bd = e, dist(ep, o) end
      end
    end
    if src == nil or teamOf(src) == teamOf(me) then return end
    local i, now = idx(src), Try(GameRules.GetGameTime) or 0
    local dir, fly = atan2(v.y, v.x), H.flying[i]
    if fly and now - fly.launchAt < 0.4 then
      fly.dir, fly.origin, fly.seen = dir, Vector(o.x, o.y, o.z or 0), true
    else
      H.phaseSeen[i] = now
      H.flying[i] = { origin = Vector(o.x, o.y, o.z or 0), dir = dir, launchAt = now, speed = HOOK_SPEED,
                      range = HOOK_RANGE, radius = HOOK_RADIUS, key = now, enemy = i, seen = true }
    end
  end)
end

local channelPending = nil
function Perf.resetDefense()
  H, SH = { phaseSeen = {}, flying = {}, clock = 0 }, { shots = {} }
  roster = { allies = {}, pudges = {} }
  channelPending = nil
end
local function channelInterrupt(me, hs, dbl, ds, now)
  if not on(ui.channelSave) then channelPending = nil return nil end
  if channelPending then
    local q = channelPending
    local current = q.isDouble and dbl or me
    if q.context ~= G or current ~= q.actor or not alive(current)
      or (q.isDouble and q.birth ~= D.bornAt) then
      channelPending = nil
      return nil
    end
    pendingBusy(q.state, now)
    if alive(q.caster) and Try(NPC.GetModifier, q.victim, "modifier_pudge_dismember") == q.mod
      and Try(NPC.GetChannellingAbility, q.caster) == q.ability and now < q.untilT then return idx(q.actor) end
    channelPending = nil
  end
  if #roster.allies==0 then return end
  local best,choices
  for _,victim in ipairs(roster.allies) do
    if alive(victim) and Try(NPC.IsIllusion,victim)~=true then
      local mod = Try(NPC.GetModifier, victim, "modifier_pudge_dismember")
      local caster = mod and Try(Modifier.GetCaster, mod)
      local ab = caster and Try(NPC.GetChannellingAbility, caster)
      if caster and alive(caster) and teamOf(caster) ~= teamOf(me) and visible(caster) and targetable(caster)
        and ab and Try(Ability.GetName, ab) == "pudge_dismember" and Try(NPC.IsChannellingAbility, caster) == true
        and Try(NPC.IsLinkensProtected, caster) ~= true and not has(caster, "modifier_item_lotus_orb_active")
        and Try(NPC.GetItem, caster, "item_mirror_shield", true) == nil then
        if not choices then
          choices={{me,hs}}
          if dbl and ds and now >= D.hookLease
            and D.bornAt then choices[2]={dbl,ds} end
        end
        for _, choice in ipairs(choices) do
          local actor, state = choice[1], choice[2]
          if actor ~= victim and alive(actor) and ready(actor, state, now) and not castingAt(actor) then
            local immune = hasState(caster, MS().MODIFIER_STATE_MAGIC_IMMUNE)
              or (MS().MODIFIER_STATE_DEBUFF_IMMUNE ~= nil and hasState(caster, MS().MODIFIER_STATE_DEBUFF_IMMUNE))
              or has(caster, "modifier_black_king_bar_immune")

            for _, spec in ipairs(Perf.lists.interrupt) do
              local it = not (immune and not spec[3]) and item(actor, spec[1]) or nil
              local ap, cp = pos(actor), pos(caster)
              local range = it and ((Try(Ability.GetCastRange, it) or spec[2]) + castBonus(actor)) or 0
              if it and ap and cp and dist(ap, cp) <= range and usable(actor, state, it, now)
                and not Effects.blocked(caster,spec[1],now) then
                local delay = (Try(NPC.GetTimeToFacePosition, actor, cp) or 0.1) + (Try(Ability.GetCastPoint, it) or 0)
                  + 2 * (Perf.avg(Enum.Flow.FLOW_OUTGOING) or 0) + 0.05
                local left = modLeft(victim, "modifier_pudge_dismember", now)
                local rank = delay + (victim == me and 0 or 2)
                local life = math.huge
                if actor == dbl then life = lifeLeft(actor, now) end
                if life ~= nil and life > delay + 0.15 and (left <= 0 or delay < left)
                  and (best == nil or rank < best.rank) then
                  best = {actor=actor,state=state,item=it,caster=caster,victim=victim,mod=mod,ability=ab,rank=rank,delay=delay}
                end
              end
            end
          end
        end
      end
    end
  end
  if best then
    local b = best

    if Try(NPC.GetChannellingAbility, b.caster) ~= b.ability
      or Try(NPC.GetModifier, b.victim, "modifier_pudge_dismember") ~= b.mod then return nil end
    if Effects.cast(b.actor,b.state,b.caster,now,b.item,"interrupt Dismember on ally",b.caster,nil) then
      b.state.pending.freeAt = nil
      channelPending = {actor=b.actor,state=b.state,caster=b.caster,victim=b.victim,mod=b.mod,ability=b.ability,
                        context=G,isDouble=b.actor==dbl,birth=D.bornAt,untilT=now+math.max(0.4,b.delay+0.25)}
      return idx(b.actor)
    end
  end
  return nil
end

return function(me, hs, dbl, ds, now)
  if now < H.clock - 5 then Perf.resetDefense() end
  H.clock = now
  classify(me,on(ui.channelSave),on(ui.hookSave))
  local interruptActor = channelInterrupt(me, hs, dbl, ds, now)
  if interruptActor then return interruptActor end
  if not alive(me) or pos(me) == nil then return end
  if #roster.pudges>0 then hookTick(me, hs, dbl, ds, now) end
  sharpTick(me,hs,dbl,ds,now)
end
end)()

local visuals = (function()
  local V = { targets = {}, clone = nil, at = -100 }
  local font, strongFont, retryAt, names = nil, nil, -100, {}
  local function text(ru, en) return langRu and ru or en end
  local function visibleUnit(u) return u ~= nil and alive(u) and visible(u) and pos(u) ~= nil end
  local function unitName(u)
    if u == nil then return "?" end
    if Try(NPC.IsLaneCreep, u) == true then return text("Крип", "Creep") end
    if Try(NPC.IsTower, u) == true then return text("Башня", "Tower") end
    local key = Try(NPC.GetUnitName, u) or "?"
    local id = tostring(langRu) .. key
    if names[id] then return names[id] end
    local value = Try(function() return GameLocalizer.Find("#" .. key) end)
    if type(value) ~= "string" or value == "" or value:sub(1, 1) == "#" then
      value = key:gsub("^npc_dota_hero_", ""):gsub("^npc_dota_", ""):gsub("_", " ")
    end
    names[id] = value
    return value
  end
  local function spellName(p)
    local key = p.key or ""
    local simple = {
      item_sheepstick = { "Хекс", "Hex" }, item_orchid = { "Орчид", "Orchid" },
      item_bloodthorn = { "Bloodthorn", "Bloodthorn" }, item_manta = { "Манта", "Manta" },
      item_hand_of_midas = { "Мидас", "Midas" }, item_force_staff = { "Форс", "Force Staff" },
      item_hurricane_pike = { "Пика", "Pike" }, arc_warden_magnetic_field = { "Купол", "Field" },
      arc_warden_spark_wraith = { "Спарк", "Spark Wraith" }, arc_warden_flux = { "Flux", "Flux" },
      item_tpscroll = { "Телепорт", "Teleport" }, item_travel_boots = { "Телепорт", "Teleport" },
      item_travel_boots_2 = { "Телепорт", "Teleport" },
    }
    local title = simple[key]
    if title then return text(title[1], title[2]) end
    local localized = Try(function() return GameLocalizer.Find("#DOTA_Tooltip_ability_" .. key) end)
    if type(localized) == "string" and localized ~= "" and localized:sub(1, 1) ~= "#" then return localized end
    return key:gsub("^item_", ""):gsub("_", " ")
  end
  local function detail(u, s, combo, now)
    if has(u, "modifier_teleporting") then return text("Телепортируется", "Teleporting") end
    for i = #(s and s.inflight or {}), 1, -1 do
      local p = s.inflight[i]
      if not p.confirmed and p.actor == u then
        local caption = text(p.inPhase and "Применяет " or "В очереди: ", p.inPhase and "Casting " or "Queued: ") .. spellName(p)
        return caption, p.target
      end
    end
    if not canAct(u) then return text("Под контролем", "Disabled") end
    local actual = apiAttackTarget(u) or unitState(u).attackTarget
    if visibleUnit(actual) and Try(NPC.IsAttacking, u) == true then
      return text("Атакует", "Attacking"), actual
    end
    if on(ui.guard) and G.guardSince ~= nil then return tr("orders blocked") end
    if combo and visibleUnit(G.target) then
      return text("Выполняет комбо", "Executing combo"), G.target
    end

    if Try(NPC.IsRunning, u) == true then return text("Идёт к цели", "Moving to target") end

    return text("Готов", "Ready")
  end
  function V.clear()
    if #V.targets > 0 then V.targets = {} end
    V.clone, V.at, V.save = nil, -100, nil
    if next(names) then names = {} end
  end
  function V.update(me, dbl, hs, ds, now, heroKey, held, rescuing, leased, interruptActor)
    V.save=nil
    if G.nightmare and G.nightmare.image and not G.nightmare.stopBy and on(ui.saveLine) then
      V.save={actor=G.nightmare.actor,goal=G.nightmare.goal}
    end
    if not dbl and not heroKey then
      if #V.targets>0 then V.targets={} end
      V.clone, V.at = nil, now
      return
    end
    Perf.clear(V.targets)
    V.clone, V.at = nil, now
    local function add(target, actor, isClone)
      if not visibleUnit(target) then return end
      for _, t in ipairs(V.targets) do
        if t.unit == target then t.actors[#t.actors + 1] = actor return end
      end
      V.targets[#V.targets + 1] = { unit = target, actors = { actor }, clone = isClone }
    end
    if heroKey and visibleUnit(me) and not rescuing and interruptActor ~= idx(me) then add(G.target, me, false) end
    if not visibleUnit(dbl) then return end
    if not V.save and on(ui.saveLine) then
      local w,o=G.duelWalk,D.saveOwner
      if G.nightmare and not G.nightmare.stopBy and G.nightmare.actor==dbl then
        V.save={actor=dbl,goal=G.nightmare.goal}
      elseif rescuing and w and w.actor==dbl and w.birth==D.bornAt and now-w.at<=0.95 and not w.stopBy
        and w.stamp and G.unitOrderAt and w.stamp==G.unitOrderAt[idx(dbl)] then
        V.save={actor=dbl,goal=w.goal}
      elseif o and o.walkGoal and o.walkActor==dbl and o.walkBirth==D.bornAt and o.walkKey==D.saveKey
        and o.walkEnemy==D.saveEnemy and now<(D.saveUntil or -100) and now<(D.hookLease or -100) then
        V.save={actor=dbl,goal=o.walkGoal}
      end
    end
    local dp, tp = pos(dbl), G.target and pos(G.target)
    local combo = not D.manual and dp ~= nil and tp ~= nil and targetable(G.target) and (held or now < G.afterUntil)
    if on(ui.linesOnly) then
      if rescuing and G.duel and G.duel.blade and not G.duel.ended then add(G.duel.enemy,dbl,true)
      elseif not rescuing and not leased and interruptActor ~= idx(dbl) then
        if combo then add(G.target, dbl, true)

        end
      end
      return
    end
    local mode, description, detailTarget = text("Клон", "Double"), nil, nil
    if rescuing then
      description = text("Защита от Duel", "Duel rescue")
      if G.duel and G.duel.ended then description=text("Два поля после Duel","Fields after Duel")
      elseif G.duel and G.duel.blade then
        description=text("Комбо по Legion","Combo on Legion")
        add(G.duel.enemy,dbl,true)
      end
    elseif G.nightmare and not G.nightmare.stopBy and G.nightmare.actor==dbl then description=text("Снимает сон Бейна","Taking Nightmare")
    elseif leased or interruptActor == idx(dbl) then description = text("Спасает союзника", "Saving an ally")
    elseif D.manual and not combo then description = tr("manual control")
    else
      description, detailTarget = detail(dbl, ds, combo, now)
      if combo then mode = mode .. text(" · комбо", " · combo") add(G.target, dbl, true)

      end
    end
    V.clone = { unit = dbl, title = mode, detail = description, target = detailTarget, life = D.life }
  end
  local function project(p)
    if p == nil or not Render or type(Render.WorldToScreen) ~= "function" then return nil end
    local ok, point, shown = pcall(Render.WorldToScreen, p)
    if ok and shown == true and point and type(point.x) == "number" and type(point.y) == "number" then return point end
  end
  local function head(u)
    local p = pos(u)
    if p then return project(Vector(p.x, p.y, p.z + (Try(NPC.GetHealthBarOffset, u) or 160))) end
  end
  local function line(a, b, color, width)
    if a and b then Try(Render.Line, a, b, color, width or 1.5) end
  end
  local function ring(p, radius, color, dashed)
    local previous = nil
    for i = 0, 28 do
      local angle = i * math.pi * 2 / 28
      local point = project(Vector(p.x + math.cos(angle) * radius, p.y + math.sin(angle) * radius, p.z))
      if not dashed or i % 2 == 0 then line(previous, point, color, 2) end
      previous = point
    end
  end
  local function tether(from,to,color)
    if not from or not to then return end
    local d=dist(from,to)
    if d<8 then return end
    local dx,dy=(to.x-from.x)/d,(to.y-from.y)/d
    local function ground(k,side)
      local x,y=from.x+dx*k-dy*side,from.y+dy*k+dx*side
      local z=World and World.GetGroundZ and Try(World.GetGroundZ,x,y) or from.z+(to.z-from.z)*k/d
      return project(Vector(x,y,z+10))
    end
    local size=math.min(34,d*0.3)
    local last=ground(0,0)
    local n=math.min(32,math.ceil(d/110))
    for i=1,n do
      local cur=ground(d*i/n,0)
      line(last,cur,color,2)
      last=cur
    end
    line(last,ground(d-size,size*0.55),color,2.5)
    line(last,ground(d-size,-size*0.55),color,2.5)
  end
  local function plate(anchor, title, subtitle, color, screen)
    if not anchor then return end
    local size = 18
    local a = Try(Render.TextSize, strongFont or font, size, title)
    local b = subtitle and Try(Render.TextSize, font, size - 1, subtitle)
    if not a then return end
    local w, h = math.max(a.x, b and b.x or 0) + 18, subtitle and size * 2 + 16 or size + 12
    local x = math.max(4, math.min(screen.x - w - 4, anchor.x - w / 2))
    local y = math.max(4, anchor.y - h - 10)
    Try(Render.FilledRect, Vec2(x, y), Vec2(x + w, y + h), Color(14, 17, 22, 225), 4)
    line(Vec2(x + 5, y + h), Vec2(x + w - 5, y + h), color, 2)
    Try(Render.Text, strongFont or font, size, title, Vec2(x + 9, y + 5), color)
    if subtitle then Try(Render.Text, font, size - 1, subtitle, Vec2(x + 9, y + size + 8), Color(240, 243, 248, 255)) end
  end
  local function cloneCard(anchor, row, color, screen)
    local size = 22
    local small, actionSize = math.max(12, size * 0.59), math.max(14, size * 0.68)
    local target = row.target and visibleUnit(row.target) and row.target or nil
    local primary, action = target and unitName(target) or row.detail, target and row.detail or nil
    if row.target and not target then primary, action = text("Цель недоступна", "Target unavailable"), nil end
    local timer = type(row.life) == "number" and string.format("%d %s", math.ceil(math.max(0, row.life)), text("с", "s")) or nil
    local a = Try(Render.TextSize, strongFont or font, size, primary)
    local b = action and Try(Render.TextSize, font, actionSize, action)
    local titleSize = Try(Render.TextSize, font, small, row.title)
    local timerSize = timer and Try(Render.TextSize, font, small, timer)
    if not a or not titleSize then return end
    local w = math.max(210, a.x + 32, (b and b.x or 0) + 32,
      titleSize.x + (timerSize and timerSize.x + 28 or 0) + 32)
    local h = small + size + (action and actionSize + 5 or 0) + 29
    local x = math.max(6, math.min(screen.x - w - 6, anchor.x - w / 2))
    local y = math.max(6, anchor.y - h - 14)
    Try(Render.FilledRect, Vec2(x + 1, y + 3), Vec2(x + w + 1, y + h + 3), Color(0, 0, 0, 75), 7)
    Try(Render.FilledRect, Vec2(x, y), Vec2(x + w, y + h), Color(16, 21, 29, 244), 6)
    Try(Render.FilledRect, Vec2(x, y + 10), Vec2(x + 3, y + h - 10), color, 1)
    Try(Render.Text, font, small, row.title, Vec2(x + 16, y + 10), color)
    if timerSize then
      local tx = x + w - timerSize.x - 14
      Try(Render.Text, font, small, timer, Vec2(tx, y + 10), Color(174, 185, 199, 255))
    end
    local contentY = y + small + 18
    Try(Render.Text, strongFont or font, size, primary, Vec2(x + 16, contentY), Color(246, 249, 255, 255))
    if action then Try(Render.Text, font, actionSize, action, Vec2(x + 16, contentY + size + 5), Color(195, 207, 224, 255)) end
    line(Vec2(anchor.x, y + h), anchor, Color(115, 205, 255, 150), 1)
  end
  function V.draw()
    if not Render or type(Render.WorldToScreen) ~= "function" or not on(ui.enabled) then return end
    local me, now = Try(Heroes.GetLocal), Try(GameRules.GetGameTime) or 0
    if me == nil or Try(NPC.GetUnitName, me) ~= Spec.ARC or now < V.at or now - V.at > 0.6 then return end
    if V.save and on(ui.saveLine) and visibleUnit(V.save.actor) then
      tether(pos(V.save.actor),V.save.goal,Color(52,235,102,230))
    end
    if V.clone==nil and #V.targets==0 then return end
    if on(ui.targetLine) then
      for _,target in ipairs(V.targets) do
        if (target.unit==G.target or G.duel and target.unit==G.duel.enemy) and visibleUnit(target.unit) then
          for _,actor in ipairs(target.actors) do
            if visibleUnit(actor) and not (V.save and actor==V.save.actor) then
              tether(pos(actor),pos(target.unit),Color(255,55,60,230))
            end
          end
        end
      end
    end
    if on(ui.linesOnly) then return end
    if not on(ui.targetVisual) and not on(ui.cloneStatus) then return end
    if (not font or not strongFont) and (now >= retryAt or now < retryAt - 5) then
      retryAt = now + 5
      font = font or Try(Render.LoadFont, "Arial", 0, 500)
      strongFont = strongFont or Try(Render.LoadFont, "Arial", 0, 700)
    end
    local screen = Try(Render.ScreenSize)
    if not font or not screen then return end
    local gold, blue = Color(255, 201, 74, 240), Color(115, 205, 255, 240)
    local heads = {}
    if on(ui.targetVisual) then
      for _, target in ipairs(V.targets) do
        if visibleUnit(target.unit) then
          local p, h = pos(target.unit), head(target.unit)
          local color = target.clone and blue or gold
          ring(p, math.max(72, (Try(NPC.GetHullRadius, target.unit) or 24) + 40), color)

          if on(ui.targetPredict) then
            local id=idx(target.unit)
            local v,q=G.track[id],G.fights[id]
            local last=q and q.target==target.unit and q.spark
            if last and last.cast.confirmed and now<last.cast.confirmedAt+last.activation then
              ring(last.point,45,color,true)
            elseif v and v.unit == target.unit and v.vx * v.vx + v.vy * v.vy > 3600 then
              ring(Vector(p.x + v.vx * 0.5, p.y + v.vy * 0.5, p.z), 45, color, true)
            end
          end
          if h then
            heads[#heads + 1] = h
            line(Vec2(h.x - 8, h.y - 14), Vec2(h.x, h.y - 6), color, 2.5)
            line(Vec2(h.x, h.y - 6), Vec2(h.x + 8, h.y - 14), color, 2.5)
            plate(Vec2(h.x, h.y - 20), text("Цель комбо", "Combo target"), nil, color, screen)
          end
        end
      end
    end
    local clone = V.clone
    if on(ui.cloneStatus) and clone and visibleUnit(clone.unit) then
      local h = head(clone.unit)
      if h then
        for _, other in ipairs(heads) do
          if math.abs(other.x - h.x) < 180 and math.abs(other.y - h.y) < 80 then h = Vec2(h.x, h.y - 58) break end
        end
        cloneCard(h, clone, blue, screen)
      end
    end
  end
  return V
end)()

local CALM = { focused = false, incoming = false, near = 0, attackers = 0, spots = {} }

local Report={}

function Report.history()
  local lines,info={},{}
  local now=Journal.elapsed(Journal.last or 0)
  for i=Journal.count-1,0,-1 do
    local row=Journal.rows[(Journal.first+i-1)%Journal.limit+1]
    local at,msg=row:match("^%[%s*([%d%.%-]+)%] (.*)$")
    at=tonumber(at)
    if at and now-at>30 then break end
    if at and msg then
      if msg:find("^start on ") or msg:find("^switch to ") or msg:find("^resume on ") or msg:find(" target=target",1,true) then
        info.target="recent"
      end
      local bad=msg:find("^API error") or msg:find("^refused") or msg:find("^queued without") or msg:find("^umbrella guard held")
      if bad and not info.problem then info.problem=row end
      if not info.field and msg:find("^close fields:") then info.field=row end
      if not info.cast and (msg:find("^confirmed actor=") or msg:find("^hero %->") or msg:find("^double %->")) then info.cast=row end
      if #lines<160 then lines[#lines+1]=row end
    end
  end
  local recent={}
  for i=#lines,1,-1 do recent[#recent+1]=lines[i] end
  return info,recent
end

function Report.describe(u,role,now)
  if not u then return role.." -",role.." absent" end
  local hp=Try(Entity.GetHealth,u) or -1
  local mana=Try(NPC.GetMana,u) or -1
  local cds={}
  for _,key in ipairs({"arc_warden_flux",Spec.FIELD,"arc_warden_spark_wraith","arc_warden_tempest_double"}) do
    local ab=Try(NPC.GetAbility,u,key)
    local cd=ab and Try(Ability.GetCooldown,ab)
    local level=ab and Try(Ability.GetLevel,ab)
    cds[#cds+1]=type(cd)=="number" and level~=0 and string.format("%.1f",cd) or "-"
  end
  local state=U[idx(u)]
  local short=string.format("%s hp%.0f mp%.0f W=%s",role,hp,mana,cds[2])
  local detail={short,"QWER="..table.concat(cds,"/")}
  if state then
    detail[#detail+1]="pending="..(state.pending and Journal.action(state.pending.key) or "-")
    detail[#detail+1]=string.format("waiting=%d extraMs=%d",#state.inflight,state.extraMs or 0)
    for key,n in pairs(state.refused) do
      if n>0 then detail[#detail+1]=string.format("refused=%s/%d retry=%.2f",Journal.action(key),n,math.max(0,(state.backoff[key] or 0)-now)) end
    end
  end
  return short,table.concat(detail," ")
end

function Report.persist(text)
  if not db then return false end
  db.arcw_lua_report=text
  return db.arcw_lua_report==text
end

function Report.display(rows,summary,saved)
  rows[#rows+1]=tr(saved and "arcw_pinned" or "arcw_local_only")
  rows[#rows+1]=tr("arcw_screen")
  for i,label in ipairs(Journal.labels) do
    local line=rows[i]
    if line or not label.Visible then Try(label.Name,label,line or "") end
    if label.Visible then Try(label.Visible,label,line~=nil) end
  end
end

function Journal.report()
  local now=Try(GameRules.GetGameTime) or 0
  local me=Try(Heroes.GetLocal)
  if me and Try(NPC.GetUnitName,me)~=Spec.ARC then me=nil end
  if not me and not Journal.active then
    local prior=Report.last
    if not prior and db then
      local saved=db.arcw_lua_report
      if type(saved)=="string" and saved:match("^arcw_lua v2 ") then
        local line=saved:match("^[^\r\n]+")
        local rows={line:match("^[^|]+"),line:match("target=([^ ]+)") or "-"}
        local clue=line:match("logs=%w+ | ([^|]+)")
        if clue then rows[3],rows[4]=clue:sub(1,36),clue:sub(37,72) end
        prior={summary=line,rows=rows,saved=true}
      end
    end
    if prior then
      local rows={tr("arcw_reopen")}
      for i=1,math.min(5,#prior.rows) do rows[#rows+1]=prior.rows[i] end
      Report.display(rows,prior.summary,prior.saved)
    else
      Journal.message("arcw_no_data")
    end
    return
  end
  local dbl=me and alive(G.double) and G.double or nil
  local target=me and G.target
  local info,events={},{}
  if Journal.active then info,events=Report.history() end
  local name=target and "target" or info.target or "-"
  local main,md=Report.describe(me,"Main",now)
  local clone,dd=Report.describe(dbl,"Double",now)
  local header=string.format("arcw_lua v2 +%.1fs %dms",Journal.elapsed(now),num(ui.orderGap,OrderControl.minMs))
  local state=string.format("target=%s combo=%s logs=%s",name,tostring(G.held==true),tostring(Journal.active))
  local reason=info.problem or info.field or info.cast
  local function brief(line)
    if not line then return "-" end
    return (line:gsub("arc_warden_",""):gsub("npc_dota_hero_",""):gsub("[^ -~]","?"))
  end
  local rows={header,tr("arcw_report_target").." "..name,main,clone}
  if reason then
    local clue=brief(reason):gsub("^%[%s*","[")
    rows[5]=clue:sub(1,36)
    if #clue>36 then rows[6]=clue:sub(37,72) end
  else
    rows[5]=tr(Journal.active and "arcw_quiet" or "arcw_now_only")
  end
  local flags={}
  for _,key in ipairs({"enabled","mainItems","cloneItems","double","cField","closePair","mantaH","mantaD",
    "aidH","aidD","pikeChase","smartCombo","tdAtTarget","linkenBlink","escape","fluxChain","sparkH","sparkD","omniSave","reserveDuel","nightmareSave","aField","guard","fast","direct"}) do
    flags[#flags+1]=key.."="..(on(ui[key]) and "1" or "0")
  end
  flags[#flags+1]="omniRadius="..tostring(num(ui.omniRadius,1000))
  flags[#flags+1]="threatRadius="..tostring(num(ui.threatRadius,3000))
  flags[#flags+1]="escapeDir="..tostring(num(ui.escapeDir,0))
  local parts={header,state,brief(reason):sub(1,150),md,dd,table.concat(flags," ")}
  for _,line in ipairs({info.problem or "",info.field or "",info.cast or ""}) do
    if line~="" and line~=reason then parts[#parts+1]=brief(line):sub(1,180) end
  end
  local summary=table.concat(parts," | ")
  local full={summary,
    "guard="..Journal.value(OrderControl.guardStatus()).." fieldBlock="..tostring(G.blockFields==true).." omniReserve="..tostring(G.omniReserve==true)}
  for _,p in ipairs({Plan.main,Plan.clone}) do
    full[#full+1]=(p==Plan.main and "main=" or "double=")..(p.order and table.concat(p.order,",") or "default")
  end
  if Journal.active then
    for _,row in ipairs(events) do full[#full+1]=row end
  else
    full[#full+1]="Recording off. Current state only."
  end
  full[#full+1]="saveMain="..num(ui.aidHpH,30).."% "..table.concat(Plan.aidH.order or {},",")
  full[#full+1]="saveDouble="..num(ui.aidHpD,30).."% "..table.concat(Plan.aidD.order or {},",")
  full[#full+1]="fieldRadius="..fieldTrigger()
  if Plan.reserve and Plan.ults then
    local function checked(widget,allowed)
      local list=Try(widget.ListEnabled,widget)
      local values={}
      if type(list)=="table" then
        for _,key in ipairs(list) do
          if allowed[key] then values[#values+1]=key end
        end
      end
      return table.concat(values,",")
    end
    full[#full+1]="reserve="..checked(Plan.reserve,Plan.index)
    full[#full+1]="ultimates="..checked(Plan.ults,Journal.ultimates)
  end
  local saved=Try(Report.persist,table.concat(full,"\n"))==true
  Report.last={rows={table.unpack(rows)},summary=summary,saved=saved}
  Report.display(rows,summary,saved)
end

local Escape={pushes={"item_hurricane_pike","item_force_staff"}}
function Escape.damage(u,h,role)
  if not alive(u) or not pos(u) or not pos(h) then return 0,0,0 end
  local d=dist(pos(u),pos(h))
  local reach=attackRange(u)+hulls(u,h)
  local approach=math.max(0,d-reach)/math.max(100,Try(NPC.GetMoveSpeed,u) or 300)
  local phys=Try(NPC.GetArmorDamageMultiplier,h) or 1
  local magic=hasState(h,MS().MODIFIER_STATE_MAGIC_IMMUNE) and 0 or (Try(NPC.GetMagicalArmorDamageMultiplier,h) or 0.75)
  local low=Try(NPC.GetTrueDamage,u) or 0
  local high=Try(NPC.GetTrueMaximumDamage,u) or low
  local dps=math.max(0,(low+high)*0.5*phys)/math.max(0.15,Try(NPC.GetSecondsPerAttack,u,false) or 1.7)
  if hasState(h,MS().MODIFIER_STATE_ATTACK_IMMUNE) or hasState(u,MS().MODIFIER_STATE_DISARMED) then dps=0 end
  local burst,mana=0,Try(NPC.GetMana,u) or 0
  local function add(ab,it)
    if not ab or not castable(u,ab) or Try(Ability.IsPassive,ab) then return end
    local name=Try(Ability.GetName,ab) or ""
    if it and role and (not Plan.allows(role,name) or (G.smartOwner==u and G.smartLocks[name])) then return end
    if not it and ((Try(Ability.GetLevel,ab) or 1)<1 or name==Spec.FIELD or name=="arc_warden_tempest_double") then return end
    if role and name=="arc_warden_spark_wraith" and not on(role==Plan.main and ui.sparkH or ui.sparkD) then return end
    local cost=Try(Ability.GetManaCost,ab) or 0
    local range=Try(Ability.GetCastRange,ab) or 0
    if cost>mana or d>(range>0 and range+castBonus(u) or math.max(reach,450)) then return end
    local base=Try(Ability.GetDamage,ab) or 0
    if name=="arc_warden_flux" then
      base=Forecast.value(ab,{"damage_per_second","damage"},base)*math.min(4,Forecast.value(ab,{"duration"},4))
    elseif name=="arc_warden_spark_wraith" then
      base=Forecast.value(ab,{"spark_damage","damage"},base)
    elseif name:find("item_dagon",1,true)==1 then
      base=Forecast.value(ab,{"damage"},base)
    elseif base<=0 and not it then
      base=Forecast.value(ab,{"damage","ability_damage"},0)
    end
    if base<=0 then return end
    local typ=Try(Ability.GetDamageType,ab)
    burst=burst+base*(typ==1 and phys or typ==4 and 1 or magic)
    mana=mana-cost
  end
  if not hasState(u,MS().MODIFIER_STATE_SILENCED) then
    for i=0,8 do add(Try(NPC.GetAbilityByIndex,u,i),false) end
  end
  if not hasState(u,MS().MODIFIER_STATE_MUTED) then
    for i=0,5 do add(Try(NPC.GetItemByIndex,u,i),true) end
  end
  return dps,burst,approach
end
function Escape.ttk(h,u,partner,hostile)
  local hp=Try(Entity.GetHealth,h) or 0
  local a,b,t=Escape.damage(u,h,not hostile and Plan.main or nil)
  local c,e,r=Escape.damage(partner,h,Plan.clone)
  if partner and (r>4 or D.manual) then c,e=0,0 end
  local function total(x)
    return a*math.max(0,x-t)+c*math.max(0,x-r)+(b+e)*math.min(1,x/1.2)
  end
  local lo,hi=0,math.max(t,r,1.2)
  if total(hi)<hp then
    if a+c<=0 then return math.huge end
    return hi+(hp-total(hi))/(a+c)
  end
  for _=1,20 do
    local mid=(lo+hi)/2
    if total(mid)>=hp then hi=mid else lo=mid end
  end
  return hi
end
function Escape.direction(me,h)
  local p=pos(me)
  local mode=num(ui.escapeDir,0)
  local q
  if mode==1 then q=Try(Input.GetWorldCursorPos)
  elseif mode==2 then
    local enemy=alive(h) and visible(h) and h or nearestHero(me,p,3000)
    if enemy and pos(enemy) then q=toward(p,pos(enemy),-600) end
  end
  if not q or dist(p,q)<1 then
    for _,unit in ipairs(Perf.list(NPCs,"npcs")) do
      if teamOf(unit)==teamOf(me) and Try(Entity.GetClassName,unit)=="CDOTA_Unit_Fountain" then q=pos(unit) break end
    end
    if not q or dist(p,q)<1 then
      local side=teamOf(me)==2 and -1 or 1
      q=Vector(side*7100,side*6600,p.z)
    end
  end
  local v=toward(p,q,1)
  return v.x-p.x,v.y-p.y
end
function Escape.tool(u,me,now)
  if not alive(u) or not canAct(u) then return end
  for _,key in ipairs(Escape.pushes) do
    local ab=useItem(u,unitState(u),key,now,0)
    if ab then
      local range=Try(Ability.GetCastRange,ab) or 0
      if u==me or (pos(u) and dist(pos(u),pos(me))<=(range>0 and range or 600)+castBonus(u)) then return ab,key end
    end
  end
end
function Escape.pushing(me)
  return has(me,"modifier_item_forcestaff_active") or has(me,"modifier_item_hurricane_pike_active")
    or has(me,"modifier_item_force_staff_active")
end
function Escape.stop(now)
  G.escape,G.escapeRetry=nil,now+0.6
  return false
end
function Escape.tick(me,hs,dbl,now,pressed,heroKey,spawning)
  local r,h=G.escape,G.target
  if not heroKey or G.retreatTarget~=h then G.retreatTarget=nil end
  if not r and not pressed and (not heroKey or not on(ui.escape) or not h or h==G.retreatTarget
    or now<(G.escapeRetry or 0) or not targetable(h) or not visible(h)) then return false end
  if not targetable(me) or not pos(me) or G.omni or has(me,Duel.mod) then return Escape.stop(now) end
  local p=pos(me)
  if not r then
    G.escapeRetry=now+0.15
    if not Escape.tool(me,me,now) and not Escape.tool(dbl,me,now) then return false end
    local foe=alive(h) and visible(h) and h or nearestHero(me,p,3000)
    local death=foe and Escape.ttk(me,foe,nil,true) or math.huge
    if not pressed then
      local ours=Escape.ttk(h,me,dbl,false)
      if death==math.huge or death>0.75*ours+0.00001 then return false end
      Note("force save TTK main+double=%.2f",ours)
    end
    local x,y=Escape.direction(me,foe)
    r={x=x,y=y,at=now,death=now+death}
    G.escape,G.pair,G.closeZone,G.arrival,G.afterUntil=r,nil,nil,nil,-100
    Note("force save manual=%s enemy TTK=%.2f",tostring(pressed),death)
  end
  if now-r.at>3.5 then return Escape.stop(now) end
  if r.cast then
    pendingBusy(r.state,now)
    if Escape.pushing(me) then r.moving=true return true end
    if not r.cast.confirmed and not r.moving then
      if not r.failed and now-r.sent<0.85 then return true end
      if r.last then return Escape.stop(now) end
    elseif not r.moving and now-(r.cast.confirmedAt or r.sent)<r.duration+0.08 then return true end
    if r.last then return Escape.stop(now) end
    r.cast,r.second,r.moving,r.failed=nil,true,nil,nil
  end
  if Escape.pushing(me) then return true end
  local mine,mkey=Escape.tool(me,me,now)
  local first,fkey=Escape.tool(dbl,me,now)
  local goal=Vector(p.x+110*r.x,p.y+110*r.y,p.z)
  local turn=Try(NPC.GetTimeToFacePosition,me,goal) or 0.15
  local urgent=r.death-now<=turn+Spec.LATENCY*2+0.48+(dbl and 0 or 0.55)
  if not dbl and mine and not urgent and not r.second then
    if spawning and now-r.at<1.1 then return true end
    if not r.tried and not spawning and not hasState(me,MS().MODIFIER_STATE_SILENCED) then
      local td=Try(NPC.GetAbility,me,"arc_warden_tempest_double")
      if td and (Try(Ability.GetLevel,td) or 1)>0 and usable(me,hs,td,now)
        and (Try(NPC.GetMana,me) or 0)>=(Try(Ability.GetManaCost,td) or 0)+(Try(Ability.GetManaCost,mine) or 0) then
        if not ready(me,hs,now) then return true end
        r.tried=true
        if send(me,hs,td,"tempest double (force save)",nil,p,now) then
          local birth={point=p,at=now,born=D.bornAt,cast=hs.pending}
          G.summon,G.doubleAt=birth,-100
          hs.pending.freeAt=nil
          hs.pending.onRefuse=function() birth.failed=true end
          return true
        end
      end
    end
  end
  if not mine and (r.second or not first) then return Escape.stop(now) end
  if facingOff(me,goal)>0.12 then
    if now>=(r.nextMove or 0) and ready(me,hs,now) then
      if direct(me,ORDER.move,nil,goal,nil) or OrderControl.orderCall(me,NPC.MoveTo,me,goal,false,false,false,false,"arcw_lua") then
        r.nextMove=now+0.12
      end
    end
    return true
  end
  local useClone=not r.second and first and (not urgent or not mine or not ready(me,hs,now))
  local u=useClone and dbl or me
  local state=unitState(u)
  local ab,key=mine,mkey
  if useClone then ab,key=first,fkey end
  if not ready(u,state,now) then return true end
  if send(u,state,ab,key,me,nil,now) then
    r.cast,r.state,r.sent,r.last=state.pending,state,now,not useClone or not mine or urgent
    r.duration=Forecast.value(ab,{"push_duration","duration"},0.4)
    if r.duration>1 then r.duration=0.4 end
    r.cast.freeAt=nil
    r.cast.onRefuse=function() r.failed=true G.retreatTarget=nil end
    if heroKey then G.retreatTarget=h end
  end
  return true
end

local menuReady = buildMenu()
if menuReady then
  applyLanguage()
end

function Script.OnUpdate()
  if not menuReady then
    menuReady = buildMenu()
    if not menuReady then return end
  end
  applyLanguage()
  local debugOn = on(ui.debug)
  G.frame = nil
  Plan.actor,Plan.partner,Plan.current,Plan.noItems=nil,nil,nil,nil

  local me = Try(Heroes.GetLocal)
  local enabled=on(ui.enabled)
  local ours = enabled and me ~= nil and Try(NPC.GetUnitName, me) == Spec.ARC
  if (not ours or not debugOn) and Journal.active then Journal.finish("disabled") Journal.message("arcw_info") end
  if not ours then
    if Perf.mainBag.unit or Perf.doubleBag.unit or Perf.enemyBag.unit then
      Perf.mainBag,Perf.doubleBag,Perf.enemyBag={},{},{}
    end
    G.omniMain,G.omni,G.slashSource,G.slashAt,G.omniHP=nil,nil,nil,nil,nil
    G.jugLive,G.jugTimes,G.jugPresent,G.omniReserve,G.omniHold,G.jugNames=nil,nil,nil,nil,nil,nil
    G.smartOwner,G.threats=nil,nil
    G.closeEnemies, G.pair, G.closeZone = nil, nil, nil
    G.held, G.wasHeld, G.heroIn = false, false, false
    G.escape,G.arrival,G.retreatTarget,G.forceDown=nil,nil,nil,nil
    G.nightmare,G.nightmareImages=nil,nil
    G.aidMain,G.aidDouble,G.roster=nil,nil,nil
    G.sparkFlights,G.mapPositions=nil,nil
    G.target, G.cand, G.duel, G.summon = nil, nil, nil, nil
    G.blockFields, G.duelWalk = nil,nil
    G.afterUntil = -100
    visuals.clear()
  end
  if not enabled then return end
  if Try(GameRules.IsPaused) == true then return end
  if not ours then G.target=nil return end
  local now = Try(GameRules.GetGameTime)
  if type(now) ~= "number" then return end
  if now < G.lastNow - 1 then Journal.finish("clock reset") reset() visuals.clear() end
  if debugOn then
    if not Journal.active then
      Journal.start(now)
      Journal.message("arcw_on")
      configReport("debug enabled")
    end
    Journal.last,Journal.main=now,me
    if Journal.dirty and now>=Journal.nextWrite then Journal.save("auto") end
  end
  G.lastNow = now
  Perf.begin(now,debugOn)

  local captured = Try(Input.IsInputCaptured) == true
  local heroKey = Try(OrderControl.down,ui.key) == true and not captured
  local doubleKey = ui.keyD ~= nil and Try(OrderControl.down,ui.keyD) == true and not captured
  if not captured then
    if (heroKey and not D.heroDown) or (doubleKey and not D.cloneDown) then D.manual=nil end
    D.heroDown,D.cloneDown=heroKey,doubleKey
  end
  local forceDown=ui.escapeKey and Try(OrderControl.down,ui.escapeKey)==true
  local forceSave=forceDown and not G.forceDown and not captured
  G.forceDown=forceDown
  local held = heroKey or doubleKey
  Plan.refresh(now,held or now<G.afterUntil)

  G.heroIn = heroKey
  if held and not G.wasHeld and G.target and alive(G.target) and now - G.releasedAt < 1 then
    Note("resume on target")
  elseif held and (not G.wasHeld or G.target == nil or not alive(G.target)) then
    local hadTarget = G.target ~= nil
    G.target, G.startAt = pickTarget(me), now

    if G.target or not G.wasHeld or hadTarget then freshFight() end
    if G.target then Note("start on target") end
  elseif held and targetMode() == 0 then

    local c = cursorHero(me)
    local cursor = Try(Input.GetWorldCursorPos)
    local tp, cp = pos(G.target), c and pos(c)

    local clearly = c and cursor and tp and cp and
      (dist(tp, cursor) > num(ui.radius, 600) or dist(cp, cursor) + 200 < dist(tp, cursor))
    if c and idx(c) ~= idx(G.target) and (clearly or not visible(G.target)) then
      if G.cand ~= idx(c) then
        G.cand, G.candSince = idx(c), now
      elseif now - G.candSince >= 0.15 then
        G.target = c
        freshFight()
        Note("switch to target  t=%.2f", Journal.comboTime(now))
      end
    else
      G.cand = nil
    end
  elseif not held and G.wasHeld then
    G.afterUntil, G.releasedAt = now + num(ui.after, 5), now
    Note("released  t=%.2f", Journal.comboTime(now))
  end
  G.wasHeld, G.held = held, held
  if not held and (now >= math.max(G.afterUntil, G.releasedAt + 1) or not alive(G.target)) then G.target = nil end

  local dbl = findDouble(me, now)
  trackDouble(me, dbl, now)
  local hs = unitState(me)
  local spawning = comboSpawn.wait(me, dbl, now)
  if G.arrival and (not held or not on(ui.tdAtTarget) or G.arrival.target~=G.target or now>G.arrival.untilAt) then G.arrival=nil end
  local solo = not held and not dbl and not spawning
  if not dbl then G.duel,G.duelWalk=nil,nil end
  G.soloIdle = solo
  Effects.watchThreats(me,now,heroKey)
  Effects.watchJug(me,now,heroKey)
  if G.omniReserve then G.pair=nil end
  G.closeEnemies = heroKey and not D.manual and not G.omniReserve and on(ui.cField) and on(ui.closePair) and G.closeBuffer or nil
  if #G.closeBuffer > 0 then Perf.clear(G.closeBuffer) end
  if not G.closeEnemies then G.closeZone=nil end

  if not heroKey or (G.pair and G.pair.close and not G.closeEnemies) then G.pair=nil end
  local hLoss, hz = hpLoss2s(me, hs, now), CALM

  if #hs.inflight>0 and (not heroKey or (G.closeEnemies and hs.pending
    and hs.pending.key=="item_manta" and now<hs.nextOrder)) then pendingBusy(hs,now) end

  Aid.update(me,hs,dbl,now,spawning)
  if Nightmare.tick(me,dbl,now,spawning) then
    visuals.update(me,dbl,hs,unitState(dbl),now,false,false,false,true,idx(dbl))
    Perf.finish(now)
    return
  end
  if not G.nightmare and Escape.tick(me,hs,dbl,now,forceSave,heroKey,spawning) then
    visuals.clear()
    Perf.finish(now)
    return
  end
  if solo then
    G.omniMain,G.omni,G.slashSource,G.slashAt,G.omniHP=nil,nil,nil,nil,nil

    visuals.update(me,nil,hs,nil,now,false,false,false,false,nil)
    Perf.finish(now)

    return
  end

  if heroKey then hz = danger(me,now,G.closeEnemies,on(ui.reserveDuel) and on(ui.cField)) end
  G.blockFields = hz.reserve==true
  if G.blockFields then G.pair=nil end
  G.heroFocused, G.heroLoss, G.heroAttackers, G.heroSpots = hz.focused, hLoss, hz.attackers, hz.spots
  local ds = dbl and unitState(dbl)
  local dLoss = ds and hpLoss2s(dbl, ds, now) or 0
  local dz = dbl and danger(dbl, now) or CALM
  local rescuing = Duel.tick(me,dbl,ds,now,dLoss,dz,spawning)
  local interruptActor
  local omni = not rescuing and Effects.omniTick(me,hs,dbl,ds,now,spawning)
  if omni then
    interruptActor=idx(me)
    G.omniHold,G.omniReserve,G.pair,G.closeZone=true,true,nil,nil
  elseif not rescuing then
    ClosePair.check(me,dbl,now)
    interruptActor=defense(me,hs,not spawning and dbl or nil,not spawning and ds or nil,now)
  end
  local leased = (omni and not held and G.omni.lease) or now < math.max(D.hookLease or -100, D.saveUntil or -100)

  local h = G.target
  local fight = h ~= nil and targetable(h)
  if debugOn and now>=(Journal.nextState or -1) then
    Journal.nextState=now+(held and 1 or 15)
    Note("state mainHP=%s mana=%s doubleHP=%s target=%s HP=%s combo=%s",
      Journal.value(Try(Entity.GetHealth,me)),Journal.value(Try(NPC.GetMana,me)),
      Journal.value(dbl and Try(Entity.GetHealth,dbl)),Journal.role(h),Journal.value(h and Try(Entity.GetHealth,h)),tostring(held))
  end
  if G.closeZone then ClosePair.track(me,hs,h,now) end
  if fight then velocity(h, now) Effects.observe(h,now) end
  if debugOn and held and h and now >= (G.debugAt or 0) then
    G.debugAt = now + 0.2
    ClosePair.diagnose(me,dbl,now,fight,spawning,leased)
    local function unit(x, s)
      if x == nil or s == nil then return "-" end
      local hex = item(x, "item_sheepstick")
      local tp, xp = pos(h), pos(x)
      return string.format("hex %s cd %.1f d %d ready %s busy %s back %.1f",
        hex and (castable(x, hex) and "ok" or "no") or "none", hex and (Try(Ability.GetCooldown, hex) or -1) or -1,
        (tp and xp) and math.floor(dist(xp, tp)) or -1, tostring(ready(x, s, now)), tostring(pendingBusy(s, now)),
        hex and math.max(0, (s.backoff["item_sheepstick"] or 0) - now) or 0)
    end
    Note("dbg t=%.2f held %.2f (states %.2f, our mods %s) lastHold %.2f ago | hero: %s | double: %s",
      Journal.comboTime(now), heldLeft(h),
      stateLeft(h, { MS().MODIFIER_STATE_STUNNED, MS().MODIFIER_STATE_HEXED, MS().MODIFIER_STATE_ROOTED }),
      tostring(holdModsLeft(h, now)), math.min(30,now - fightState(h, now).lastHoldAt), unit(me, hs), unit(dbl, ds))
  end

  local priority=false
  if fight and held and not rescuing then
    local shield=Try(NPC.IsLinkensProtected,h)==true
    local main=heroKey and not omni and alive(me) and interruptActor~=idx(me)
    if main and shield and on(ui.mainItems) and not on(ui.blink) and Entry.manualBlink(me) then G.waitBlink=me end
    local q=G.fights[idx(h)]
    if on(ui.linkenBlink) and (shield or q and (q.queuedHex or q.hexFollow))
      and visible(h) and not hasState(h,MS().MODIFIER_STATE_MAGIC_IMMUNE) and not debuffImmune(h)
      and not counterspell(h) and not (on(ui.lotus) and has(h,"modifier_item_lotus_orb_active")) then
      local clone=dbl and not D.manual and not spawning and not leased and interruptActor~=idx(dbl) and dbl or nil
      Plan.actor,Plan.partner,Plan.current=me,clone,Plan.main
      priority=Entry.sequence(main and me or nil,hs,clone,ds,h,now,shield)
      Plan.actor,Plan.partner,Plan.current=nil,nil,nil
    end
  end
  if not priority and heroKey and not omni and (h or (G.threats and next(G.threats))) and alive(me) and interruptActor ~= idx(me) and not rescuing and ready(me, hs, now) then
    if fight then
      local available = not D.manual and dbl and not spawning and not leased and interruptActor ~= idx(dbl)
      step(me, hs, true, not D.manual and dbl or nil, h, now, hLoss, hz, available)
    elseif not (h and manaBoots(me,hs,now)) and G.threats then
      Effects.smartCombo(me,hs,now)
    end
  end
  spawning = comboSpawn.wait(me, dbl, now)

  local inCombo = false
  if dbl then
    local dp, tp = pos(dbl), h and pos(h)
    inCombo = not D.manual and dp ~= nil and tp ~= nil and (held
      or (fight and now < G.afterUntil))
    inCombo = inCombo and fight
  end

  if not priority and dbl and interruptActor ~= idx(dbl) and not spawning and not leased and not rescuing and ready(dbl, ds, now) then
    local openingNow=inCombo and held and (G.arrival or on(ui.linkenBlink) and Try(NPC.IsLinkensProtected,h))
    local gave = not openingNow and protectMain(dbl,ds,me,now)
    if not gave and inCombo then
      if fight then step(dbl, ds, false, me, h, now, dLoss, dz) else manaBoots(dbl,ds,now) end
    end
  end
  if heroKey and fight and on(ui.units) then unitsJoin(me, dbl, h, now) end


  visuals.update(me, dbl, hs, ds, now, heroKey, held, rescuing, leased, interruptActor)

  Perf.finish(now)
end

function Script.OnDraw() visuals.draw() end

function OrderControl.isDouble(u,me)
  if not u or u==me or not alive(u) or teamOf(u)~=teamOf(me) then return false end
  if u==G.double then return true end
  if Try(NPC.GetUnitName,u)~=Spec.ARC or not has(u,Spec.DOUBLE_MOD) then return false end
  local td=Try(NPC.GetAbility,me,"arc_warden_tempest_double")
  local dbl=td and CustomEntities and Try(CustomEntities.GetTempestDouble,td)
  if dbl then return dbl==u end
  return Try(NPC.GetOwnerNPC,u)==me or Try(Entity.OwnedBy,u,me)==true
end

function OrderControl.issuers(data,player,me)
  local kind=data.orderIssuer
  local I=Enum.PlayerOrderIssuer or {}
  if kind==(I.DOTA_ORDER_ISSUER_HERO_ONLY or 2) then return me end
  if kind==(I.DOTA_ORDER_ISSUER_SELECTED_UNITS or 0) then
    local selected=Try(Player.GetSelectedUnits,player)
    if selected and selected[1] then return nil,selected end
  end
  local u=data.npc or data.unit
  if type(u)=="table" and u[1]~=nil then return nil,u end
  return u
end

function OrderControl.manualUnit(u,me,now)
  if u==me then
    D.playerAt=now
  elseif OrderControl.isDouble(u,me) then
    if G.nightmare and G.nightmare.actor==u then G.nightmare=nil end
    if G.held or now<(G.afterUntil or -100) then return end
    D.manual=true
    G.arrival,G.pair,G.closeZone=nil,nil,nil
    G.afterUntil=-100
    G.duelWalk=nil
  elseif Try(NPC.IsIllusion,u)==true and Try(NPC.GetUnitName,u)==Spec.ARC then
    if G.nightmare and G.nightmare.actor==u then G.nightmare=nil end
    G.imageManual[idx(u)]=now+0.5
  end
end

function OrderControl.handleOrder(data,prepare)
  if type(data)~="table" or data.identifier=="arcw_lua" or not on(ui.enabled) then return true end
  local tagged=type(data.identifier)=="string" and data.identifier~=""
  if not tagged and not prepare then return true end
  local player=Try(Players.GetLocal)
  if not player or (data.player and data.player~=player) then return true end
  local me=Try(Heroes.GetLocal)
  if not me or Try(NPC.GetUnitName,me)~=Spec.ARC then return true end
  local unit,units=OrderControl.issuers(data,player,me)
  if tagged then
    if units then
      for _,u in ipairs(units) do
        if not OrderControl.isDouble(u,me) then return true end
      end
    elseif not OrderControl.isDouble(unit,me) then return true end
    G.droppedOrders=(G.droppedOrders or 0)+1
    if Journal.active then
      local now=Try(GameRules.GetGameTime) or 0
      if now-(G.droppedNoteAt or -100)>=5 then
        G.droppedNoteAt=now
        Note("blocked external orders to Tempest Double: %d",G.droppedOrders)
      end
    end
    return false
  end
  if prepare and data.player==player then
    local now=Try(GameRules.GetGameTime) or 0
    if units then
      for _,u in ipairs(units) do OrderControl.manualUnit(u,me,now) end
    elseif unit then OrderControl.manualUnit(unit,me,now) end
  end
  return true
end

function OrderControl.prepareOrder(data)
  return OrderControl.handleOrder(data,true)
end

function OrderControl.filterOrder(data)
  return OrderControl.handleOrder(data,false)
end

function OrderControl.bindOrders(callbacks)
  callbacks.OnPrepareUnitOrders = OrderControl.prepareOrder
  callbacks.OnAddUnitOrder = OrderControl.filterOrder
end
OrderControl.bindOrders(Script)

function Script.OnEntityHurt(data)
  local s=data and Aid.watch(data.target)
  if s then Aid.landed(data,s) end
  if G.sparkFlights and #G.sparkFlights>0 and data and data.ability and data.target and data.source then
    local key=Try(Ability.GetName,data.ability)
    for i,flight in ipairs(G.sparkFlights) do
      if flight.target==data.target and flight.source==data.source and flight.key==key then
        table.remove(G.sparkFlights,i)
        break
      end
    end
  end
  if Journal.active and data and data.target and (data.target==Journal.main or data.target==G.double or data.target==G.target) then
    local now=Try(GameRules.GetGameTime) or Journal.last
    if now>=(Journal.nextHit or -100) then
      Journal.last,Journal.nextHit=now,now+0.2
      Note("hit target=%s source=%s ability=%s damage=%.1f hp=%s",Journal.role(data.target),Journal.role(data.source),
        data.ability and Journal.action(Try(Ability.GetName,data.ability)) or "-",tonumber(data.damage) or 0,Journal.value(Try(Entity.GetHealth,data.target)))
    end
  end
  if G.omniMain then Try(Effects.omniHit,data) end
end

function Script.OnGameEnd() Journal.finish("match end") Plan.held=false visuals.clear() reset() end

return Script

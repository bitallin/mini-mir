GODOT_BIN ?= godot
BLENDER_BIN ?= blender
GO_BIN ?= go
PYTHON_BIN ?= $(if $(wildcard .venv/Scripts/python.exe),.venv/Scripts/python.exe,.venv/bin/python)
EXE := $(if $(filter Windows_NT,$(OS)),.exe,)
RENDERER ?= gl_compatibility
OUT ?= build
SERVER_ADDR ?= 127.0.0.1:8080
WORLD_URL ?= ws://127.0.0.1:8080/world
SERVER_ARGS ?=
REALM_SERVER_URL ?= http://127.0.0.1:8080
MULTIPLAYER_ARGS ?=
PERSISTENCE_ARGS ?=
REALM_ARGS ?=
PHASE6_ARGS ?=
PHASE7_ARGS ?=
PHASE8_ARGS ?=
WEAK_NETWORK_ARGS ?=
WORLD_LOAD_ARGS ?=
WORLD_LOAD_POSTGRES_ARGS ?=
WORLDLOAD := $(abspath $(OUT)/bin/worldload)$(EXE)
PHASE7PROBE := $(abspath $(OUT)/bin/phase7probe)$(EXE)
CONTINENTPROBE := $(abspath $(OUT)/bin/continentprobe)$(EXE)
CONTINENT_ARGS ?=
OPSADMIN := $(abspath $(OUT)/bin/opsadmin)$(EXE)
ANDROID_JAVA ?= $(JAVA_HOME)
ANDROID_SDK ?= $(ANDROID_HOME)
ANDROID_TEMPLATES ?= $(HOME)/.local/share/godot/export_templates/4.7.2.stable
GRADLE_ARCHIVE ?=
CLIENT := apps/client
SERVER := $(abspath $(OUT)/bin/mini-legend-server)$(EXE)
SERVER_CONTENT := $(abspath $(OUT)/server-content/maps.json)
ASSET_DIR := $(CLIENT)/assets/generated
ASSET := $(ASSET_DIR)/phase0_beacon.glb
ASSET_REPORT := $(OUT)/assets/phase0_beacon.json
MAP_SCHEMA := shared/schemas/map.schema.json
MAPS ?= nightfall_ashroad crown_sanctum embermoon_city embermoon_wilds bonecrypt_1 bonecrypt_2 bonecrypt_3 bonecrypt_4 drowned_mire_1 drowned_mire_2 drowned_mire_3 drowned_mire_4 cinder_forge_1 cinder_forge_2 cinder_forge_3 cinder_forge_4 frostcrow_keep_1 frostcrow_keep_2 frostcrow_keep_3 frostcrow_keep_4 abyssal_moonwell_1 abyssal_moonwell_2 abyssal_moonwell_3 abyssal_moonwell_4 frostfall_outpost
GODOT_CHECK := tools/development/godot-check.sh "$(GODOT_BIN)"
PREVIEW_DIR := $(abspath $(OUT)/preview/$(RENDERER))

.PHONY: check doctor asset map-scene phase2-assets phase2-asset-test phase2-preview phase2-3-preview phase2-4-preview phase2-change-cycle warrior-prototype warrior-prototype-test content content-test client-import client-check client-run client-online client-realm android-export-test android-pack-check android-debug server-build server-check server-run multiplayer-check multiplayer-touch-check persistence-check weak-network-check world-load world-load-postgres preview combat-check phase3-check growth-check phase4-check realm-check phase5-check phase6-e2e phase6-check phase7-e2e phase7-check phase7probe-build worldload-build opsadmin-build phase8-e2e phase8-check continentprobe-build continent-e2e continent-check equipment-e2e equipment-check inventory-e2e inventory-visual inventory-check character-e2e character-check warrior-e2e warrior-versus-e2e warrior-check warrior-fx-preview warrior-showcase warrior-animation-preview warrior-feel-preview travel-e2e travel-check camera-check camera-bench camera-e2e
check: doctor content-test phase2-asset-test client-check android-export-test android-pack-check server-check multiplayer-check multiplayer-touch-check persistence-check weak-network-check

doctor:
	GODOT_BIN="$(GODOT_BIN)" BLENDER_BIN="$(BLENDER_BIN)" GO_BIN="$(GO_BIN)" PYTHON_BIN="$(PYTHON_BIN)" tools/development/check-env.sh

asset:
	"$(BLENDER_BIN)" --background --factory-startup --python-exit-code 1 --python production/generators/beacon.py -- \
		production/art/fixtures/beacon.json "$(ASSET)" "$(ASSET_REPORT)"

map-scene:
	mkdir -p "$(ASSET_DIR)/maps" "$(OUT)/phase2-map"
	for map in $(MAPS); do \
		gen=$$("$(PYTHON_BIN)" -c "import json; print(json.load(open('production/art/maps/$$map.json', encoding='utf-8'))['generator'])"); \
		"$(BLENDER_BIN)" --background --factory-startup --python-exit-code 1 --python "$$gen" -- \
			"content/maps/$$map.json" "production/art/maps/$$map.json" \
			"$(ASSET_DIR)/maps/$$map.glb" "$(OUT)/phase2-map/$$map-report.json" || exit 1; \
	done
	cp "$(OUT)/phase2-map/nightfall_ashroad-report.json" "$(OUT)/phase2-map/scene-report.json"

phase2-assets:
	"$(PYTHON_BIN)" tools/asset_pipeline/build.py --blender "$(BLENDER_BIN)" --out "$(OUT)/phase2-assets" --client "$(CLIENT)"

phase2-asset-test:
	BLENDER_BIN="$(BLENDER_BIN)" "$(PYTHON_BIN)" -m unittest discover -s tools/asset_pipeline

phase2-preview:
	RENDERER="$(RENDERER)" GODOT_BIN="$(GODOT_BIN)" BLENDER_BIN="$(BLENDER_BIN)" PYTHON_BIN="$(abspath $(PYTHON_BIN))" \
		xvfb-run -a -s '-screen 0 1280x800x24' production/art/phase2_assets/capture.sh "$(OUT)/phase2-preview"

phase2-3-preview:
	RENDERER="$(RENDERER)" GODOT_BIN="$(GODOT_BIN)" BLENDER_BIN="$(BLENDER_BIN)" PYTHON_BIN="$(abspath $(PYTHON_BIN))" \
		xvfb-run -a -s '-screen 0 1280x800x24' production/art/phase2_3/capture.sh "$(OUT)/phase2-3-preview"

phase2-4-preview:
	RENDERER="$(RENDERER)" GODOT_BIN="$(GODOT_BIN)" BLENDER_BIN="$(BLENDER_BIN)" PYTHON_BIN="$(abspath $(PYTHON_BIN))" \
		xvfb-run -a -s '-screen 0 1280x800x24' production/art/phase2_4/capture.sh "$(OUT)/phase2-4-preview"

warrior-prototype:
	RENDERER="$(RENDERER)" GODOT_BIN="$(GODOT_BIN)" BLENDER_BIN="$(BLENDER_BIN)" PYTHON_BIN="$(abspath $(PYTHON_BIN))" \
		xvfb-run -a -s '-screen 0 1280x800x24' production/art/prototypes/warrior/capture.sh "$(OUT)/warrior-prototype"

warrior-prototype-test:
	BLENDER_BIN="$(BLENDER_BIN)" "$(PYTHON_BIN)" -m unittest discover -s tools/asset_pipeline -p 'test_warrior_prototype.py' -v

phase2-change-cycle:
	"$(PYTHON_BIN)" tools/asset_pipeline/change_cycle.py --blender "$(BLENDER_BIN)" --godot "$(GODOT_BIN)" --out "$(OUT)/phase2-assets/change-cycle"

content: asset phase2-assets map-scene
	mkdir -p "$(OUT)/content-manifests"
	rm -f "$(OUT)/content-manifests/"*.json
	cp "$(ASSET_REPORT)" "$(OUT)/content-manifests/"
	cp "$(OUT)/phase2-assets/manifests/"*.json "$(OUT)/content-manifests/"
	"$(PYTHON_BIN)" tools/content_pipeline/build_maps.py "$(MAP_SCHEMA)" content/maps "$(OUT)/content-manifests" "$(ASSET_DIR)" \
		"$(CLIENT)/generated/maps.json" "$(OUT)/server-content/maps.json" \
		--combat content/combat --monsters content/monsters \
		--items content/items --growth content/growth --affixes content/affixes \
		--skills content/skills --npcs content/npcs --quests content/quests --portals content/portals \
			--events content/events --character content/character --atlas content/atlas
	for map in $(MAPS); do \
		"$(PYTHON_BIN)" tools/content_pipeline/minimap.py "$(CLIENT)/generated/maps.json" "map.$$map" \
			"$(CLIENT)/generated/minimap_$$map.png" || exit 1; \
		cp "production/art/maps/$$map.json" "$(CLIENT)/generated/map_style_$$map.json"; \
	done
	cp production/art/maps/nightfall_ashroad.json "$(CLIENT)/generated/map_style.json"
	"$(PYTHON_BIN)" tools/content_pipeline/sync_map_kits.py --repo-root . \
		--target "$(CLIENT)/assets/generated/map_kit" --manifest "$(CLIENT)/generated/map_kits.json"
	"$(PYTHON_BIN)" tools/content_pipeline/atlas_icons.py --repo-root .
	"$(PYTHON_BIN)" tools/content_pipeline/atlas_art.py --repo-root .
	"$(PYTHON_BIN)" tools/content_pipeline/sync_runtime.py --repo-root . \
		--target "$(CLIENT)/assets/combat/audio" --manifest "$(CLIENT)/generated/combat_audio.json"

content-test:
	"$(PYTHON_BIN)" -m unittest discover -s tools/content_pipeline
	"$(PYTHON_BIN)" -m unittest discover -s production/art/audio -p 'test_*.py'

client-import: content
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --import

client-check: client-import
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/phase0_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/character_panel_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/warrior_panel_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/combat_feel_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/attack_cycle_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/combat_hud_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/embermoon_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/camera_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/map_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/assets_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/maps_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/map_kit_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/touch_move_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/mobile_entry_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/world_connection_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/realm_entry_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --quit-after 3

client-run: client-import
	"$(GODOT_BIN)" --path "$(CLIENT)"

client-online: client-import
	"$(GODOT_BIN)" --path "$(CLIENT)" res://world/online_world.tscn -- --world-url "$(WORLD_URL)"

client-realm: client-import
	"$(GODOT_BIN)" --path "$(CLIENT)" res://bootstrap/realm_entry.tscn -- --server-url "$(REALM_SERVER_URL)"

android-export-test:
	"$(PYTHON_BIN)" -m unittest discover -s tools/development -p 'test_android_debug_export.py'

android-pack-check: client-import
	mkdir -p "$(OUT)/android/empty"
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --export-pack Android "$(abspath $(OUT)/android/phase1.pck)"
	$(GODOT_CHECK) --headless --path "$(abspath $(OUT)/android/empty)" \
		--main-pack "$(abspath $(OUT)/android/phase1.pck)" --script "$(abspath tools/development/android-pack-smoke.gd)"

android-debug: android-pack-check
	"$(PYTHON_BIN)" tools/development/android-debug-export.py --godot "$(GODOT_BIN)" --project "$(CLIENT)" \
		--java "$(ANDROID_JAVA)" --sdk "$(ANDROID_SDK)" --templates "$(ANDROID_TEMPLATES)" \
		--work "$(OUT)/android-env" --output "$(OUT)/android/mini-legend-debug.apk" $(if $(GRADLE_ARCHIVE),--gradle-archive "$(GRADLE_ARCHIVE)")

server-check: server-build
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test -race ./...
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" vet ./...

server-build:
	mkdir -p "$(OUT)/bin"
	cd apps/server && CGO_ENABLED=0 GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" build -trimpath -o "$(SERVER)" .

MAP_ID ?= map.nightfall_ashroad
server-run: content server-build
	"$(SERVER)" -addr "$(SERVER_ADDR)" -content "$(SERVER_CONTENT)" -map "$(MAP_ID)" $(SERVER_ARGS)

multiplayer-check: client-import server-build
	"$(PYTHON_BIN)" tools/multiplayer/check.py --godot "$(GODOT_BIN)" --project "$(CLIENT)" \
		--server "$(SERVER)" --content "$(SERVER_CONTENT)" --output "$(OUT)/multiplayer" $(MULTIPLAYER_ARGS)

multiplayer-touch-check: client-import server-build
	"$(PYTHON_BIN)" tools/multiplayer/check.py --godot "$(GODOT_BIN)" --project "$(CLIENT)" \
		--server "$(SERVER)" --content "$(SERVER_CONTENT)" --output "$(OUT)/multiplayer-touch" --touch $(MULTIPLAYER_ARGS)

persistence-check: client-import server-build
	"$(PYTHON_BIN)" tools/development/persistence-check.py --go "$(GO_BIN)" --python "$(abspath $(PYTHON_BIN))" \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" --server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--output "$(OUT)/persistence" $(PERSISTENCE_ARGS)

weak-network-check: client-import server-build
	"$(PYTHON_BIN)" tools/multiplayer/weak_network_check.py --godot "$(GODOT_BIN)" --project "$(CLIENT)" \
		--server "$(SERVER)" --content "$(SERVER_CONTENT)" --output "$(OUT)/weak-network" $(WEAK_NETWORK_ARGS)

world-load: content server-build
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" run ./cmd/worldload \
		-server "$(SERVER)" -content "$(SERVER_CONTENT)" \
		-output "$(abspath $(OUT))/world-load/world-load.json" $(WORLD_LOAD_ARGS)

worldload-build:
	mkdir -p "$(OUT)/bin"
	cd apps/server && CGO_ENABLED=0 GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" build -trimpath -o "$(WORLDLOAD)" ./cmd/worldload

realm-check: client-import server-build worldload-build
	xvfb-run -a -s '-screen 0 1280x800x24' "$(PYTHON_BIN)" tools/realm/check.py \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" --server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--worldload "$(WORLDLOAD)" --output "$(abspath $(OUT))/realm" $(REALM_ARGS)

phase5-check:
	tools/development/phase5-check.sh

phase6-e2e: client-import server-build worldload-build
	xvfb-run -a -s '-screen 0 1280x800x24' "$(PYTHON_BIN)" tools/phase6/check.py \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" --server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--worldload "$(WORLDLOAD)" --output "$(abspath $(OUT))/phase6" $(PHASE6_ARGS)

phase6-check:
	tools/development/phase6-check.sh

phase7probe-build:
	mkdir -p "$(OUT)/bin"
	cd apps/server && CGO_ENABLED=0 GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" build -trimpath -o "$(PHASE7PROBE)" ./cmd/phase7probe

phase7-e2e: client-import server-build phase7probe-build
	xvfb-run -a -s '-screen 0 1280x800x24' "$(PYTHON_BIN)" tools/phase7/check.py \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" --server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--probe "$(PHASE7PROBE)" --output "$(abspath $(OUT))/phase7" $(PHASE7_ARGS)

phase7-check:
	tools/development/phase7-check.sh

continentprobe-build:
	mkdir -p "$(OUT)/bin"
	cd apps/server && CGO_ENABLED=0 GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" build -trimpath -o "$(CONTINENTPROBE)" ./cmd/continentprobe

continent-e2e: client-import server-build continentprobe-build
	xvfb-run -a -s '-screen 0 1280x800x24' "$(PYTHON_BIN)" tools/first_continent/check.py \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" --server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--probe "$(CONTINENTPROBE)" --output "$(abspath $(OUT))/first-continent" $(CONTINENT_ARGS)

continent-check:
	tools/development/continent-check.sh

opsadmin-build:
	mkdir -p "$(OUT)/bin"
	cd apps/server && CGO_ENABLED=0 GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" build -trimpath -o "$(OPSADMIN)" ./cmd/opsadmin

phase8-e2e: client-import server-build worldload-build opsadmin-build
	xvfb-run -a -s '-screen 0 1280x800x24' "$(PYTHON_BIN)" tools/phase8/check.py \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" --server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--worldload "$(WORLDLOAD)" --opsadmin "$(OPSADMIN)" --output "$(abspath $(OUT))/phase8" $(PHASE8_ARGS)

phase8-check:
	tools/development/phase8-check.sh

world-load-postgres: content server-build
	mkdir -p "$(abspath $(OUT))/bin"
	cd apps/server && CGO_ENABLED=0 GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" build -trimpath -o "$(WORLDLOAD)" ./cmd/worldload
	"$(PYTHON_BIN)" tools/development/world-load-postgres.py --worldload "$(WORLDLOAD)" \
		--server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--output "$(abspath $(OUT))/world-load/world-load-postgres-24.json" $(WORLD_LOAD_POSTGRES_ARGS)

preview: client-import
	mkdir -p "$(PREVIEW_DIR)"
	$(GODOT_CHECK) --path "$(CLIENT)" --rendering-method "$(RENDERER)" --audio-driver Dummy \
		--resolution 960x540 --write-movie "$(PREVIEW_DIR)/frame.png" --fixed-fps 30 --quit-after 3
	test -s "$(PREVIEW_DIR)/frame00000002.png"

.PHONY: postgres-check
postgres-check:
	tools/development/postgres-check.sh

# Phase 3 authoritative combat slice: Go world + real Godot clients.
COMBAT_ARGS ?=
combat-check: client-import server-build
	mkdir -p "$(abspath $(OUT))/combat"
	xvfb-run -a -s '-screen 0 1280x720x24' "$(PYTHON_BIN)" tools/combat/check.py \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" --server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--output "$(abspath $(OUT))/combat" $(COMBAT_ARGS)

# Phase 3 local gate (no physical device): see docs/reports/PHASE_3_COMBAT.md.
phase3-check:
	tools/development/phase3-check.sh

# Phase 4 growth slice: loot, pickup, bag/equip, level-up, contention and retry.
GROWTH_ARGS ?=
growth-check: client-import server-build
	mkdir -p "$(abspath $(OUT))/growth"
	xvfb-run -a -s '-screen 0 1280x720x24' "$(PYTHON_BIN)" tools/growth/check.py \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" --server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--output "$(abspath $(OUT))/growth" $(GROWTH_ARGS)

# Phase 4 local gate (no physical device): see docs/reports/PHASE_4_GROWTH.md.
phase4-check:
	tools/development/phase4-check.sh

# Equipment system slice: character panel, gear exterior, affixes, persistence.
EQUIPMENT_ARGS ?=
equipment-e2e: client-import server-build
	mkdir -p "$(abspath $(OUT))/equipment"
	xvfb-run -a -s '-screen 0 1280x720x24' "$(PYTHON_BIN)" tools/equipment/check.py \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" --server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--output "$(abspath $(OUT))/equipment" $(EQUIPMENT_ARGS)

equipment-check:
	"$(PYTHON_BIN)" -m unittest discover -s tools/content_pipeline -p 'test_equipment_content.py'
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test ./... -run 'TestEquipment' -count=1

# Inventory system slice: capacity, stacking, filters, compare, salvage, enhance,
# currencies, persistence and idempotency.
INVENTORY_ARGS ?=
inventory-e2e: client-import server-build
	mkdir -p "$(abspath $(OUT))/inventory-check"
	xvfb-run -a -s '-screen 0 1280x800x24' "$(PYTHON_BIN)" tools/inventory/check.py \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" --server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--output "$(abspath $(OUT))/inventory-check" $(INVENTORY_ARGS)

inventory-visual: client-import
	mkdir -p "$(abspath $(OUT))/inventory-visual"
	xvfb-run -a -s '-screen 0 2400x1080x24' "$(PYTHON_BIN)" tools/inventory/visual.py \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" \
		--output "$(abspath $(OUT))/inventory-visual"

inventory-check:
	"$(PYTHON_BIN)" -m unittest discover -s tools/content_pipeline -p 'test_inventory_content.py'
	"$(PYTHON_BIN)" -m unittest discover -s tools/content_pipeline -p 'test_growth_content.py'
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test ./... -run 'TestInventory' -count=1

# Character panel slice: multi-tab UI, skills, buffs, talents, titles, fashion,
# guild, PK, artifacts, combat integration and persistence.
CHARACTER_ARGS ?=
character-e2e: client-import server-build
	mkdir -p "$(abspath $(OUT))/character"
	xvfb-run -a -s '-screen 0 1280x720x24' "$(PYTHON_BIN)" tools/character/check.py \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" --server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--output "$(abspath $(OUT))/character" $(CHARACTER_ARGS)

character-check:
	"$(PYTHON_BIN)" -m unittest discover -s tools/content_pipeline -p 'test_character_content.py'
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test ./... -run 'TestCharacter' -count=1

# Map, navigation and travel system: minimap, atlas big map, auto-pathing,
# direct map travel, town return, random scrolls, cross-map/cross-continent travel and
# real Go + PostgreSQL + Godot end-to-end acceptance.
TRAVEL_ARGS ?=
travel-e2e: client-import server-build
	mkdir -p "$(abspath $(OUT))/travel"
	xvfb-run -a -s '-screen 0 1280x720x24' "$(PYTHON_BIN)" tools/travel/check.py \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" --server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--output "$(abspath $(OUT))/travel" $(TRAVEL_ARGS)

travel-check:
	"$(PYTHON_BIN)" -m unittest discover -s tools/content_pipeline -p 'test_atlas_content.py'
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test ./... -run 'TestTravel|TestTownBind|TestNavigate|TestCrossMap|TestRandom|TestWayfinder|TestValidAction|TestValidateAtlas|TestRealAtlas' -count=1
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/map_smoke.gd


# Game camera, HUD readability, crowd LOD/VFX and AOI acceptance. The rendered
# bench runs the real CombatStage/HUD with formal assets at 16:9/19.5:9/20:9;
# real PostgreSQL/Go/Godot multiplayer evidence uses travel-e2e/warrior-versus-e2e.
camera-bench:
	mkdir -p "$(abspath $(OUT))/camera/bench"
	"$(PYTHON_BIN)" tools/camera/check.py --godot "$(GODOT_BIN)" --project "$(CLIENT)" \
		--output "$(abspath $(OUT))/camera/bench" $(CAMERA_ARGS)

camera-check:
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/camera_smoke.gd
	$(MAKE) camera-bench GODOT_BIN="$(GODOT_BIN)" OUT="$(OUT)" CAMERA_ARGS="$(CAMERA_ARGS)"

camera-e2e: camera-check warrior-versus-e2e travel-e2e

# Warrior class combat kit: 13 skills, data-driven runtime, authoritative
# damage/status, distinct icon/VFX/SFX and persistence/regression e2e.
WARRIOR_ARGS ?=
WARRIOR_VERSUS_ARGS ?=
WARRIOR_SHOWCASE_ARGS ?=
CAMERA_ARGS ?=
warrior-e2e: client-import server-build
	mkdir -p "$(abspath $(OUT))/warrior"
	xvfb-run -a -s '-screen 0 1280x720x24' "$(PYTHON_BIN)" tools/warrior/check.py \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" --server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--output "$(abspath $(OUT))/warrior" $(WARRIOR_ARGS)

warrior-check:
	"$(PYTHON_BIN)" -m unittest discover -s tools/content_pipeline -p 'test_character_content.py'
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test ./... -run 'TestWarrior' -count=1
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/combat_feel_smoke.gd

warrior-fx-preview: client-import
	mkdir -p "$(abspath $(OUT))/warrior-fx"
	xvfb-run -a -s '-screen 0 1280x720x24' "$(GODOT_BIN)" --path "$(CLIENT)" \
		--rendering-method gl_compatibility --resolution 960x540 \
		--script res://tests/warrior_fx_preview.gd -- --out="$(abspath $(OUT))/warrior-fx"

warrior-versus-e2e: client-import server-build
	mkdir -p "$(abspath $(OUT))/warrior-versus"
	xvfb-run -a -s '-screen 0 1280x720x24' "$(PYTHON_BIN)" tools/warrior/versus_check.py \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" --server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--output "$(abspath $(OUT))/warrior-versus" $(WARRIOR_VERSUS_ARGS)

warrior-showcase: client-import server-build
	mkdir -p "$(abspath $(OUT))/warrior-showcase"
	xvfb-run -a -s '-screen 0 1280x720x24' "$(PYTHON_BIN)" tools/warrior/showcase.py \
		--godot "$(GODOT_BIN)" --project "$(CLIENT)" --server "$(SERVER)" --content "$(SERVER_CONTENT)" \
		--output "$(abspath $(OUT))/warrior-showcase" --blender "$(BLENDER_BIN)" $(WARRIOR_SHOWCASE_ARGS)

warrior-animation-preview: client-import
	mkdir -p "$(abspath $(OUT))/anim-preview/male" "$(abspath $(OUT))/anim-preview/female"
	xvfb-run -a -s '-screen 0 1280x720x24' "$(GODOT_BIN)" --path "$(CLIENT)" \
		--rendering-method gl_compatibility --resolution 960x540 --audio-driver Dummy \
		--script res://tests/warrior_animation_preview.gd -- --out="$(abspath $(OUT))/anim-preview/male"
	xvfb-run -a -s '-screen 0 1280x720x24' "$(GODOT_BIN)" --path "$(CLIENT)" \
		--rendering-method gl_compatibility --resolution 960x540 --audio-driver Dummy \
		--script res://tests/warrior_animation_preview.gd -- \
		--out="$(abspath $(OUT))/anim-preview/female" --asset=asset.waywatcher_female --prefix=female_

warrior-feel-preview: client-import
	mkdir -p "$(abspath $(OUT))/feel-preview"
	xvfb-run -a -s '-screen 0 1280x720x24' "$(GODOT_BIN)" --path "$(CLIENT)" \
		--rendering-method gl_compatibility --resolution 960x540 --audio-driver Dummy \
		--script res://tests/warrior_feel_preview.gd -- --out="$(abspath $(OUT))/feel-preview"

# Editor-only art pipeline. Keep candidates and local review state out of the game bundle.
ART_GODOT ?= $(if $(shell command -v "$(GODOT_BIN)" 2>/dev/null),$(GODOT_BIN),$(firstword $(wildcard $(HOME)/.local/share/mini-legend-tools/Godot*linux.x86_64)))
ART_DIR := $(abspath build/atelier)
ART_RUN := xvfb-run -a -s '-screen 0 1680x1120x24' tools/development/godot-check.sh "$(ART_GODOT)" --path "$(CLIENT)" --audio-driver Dummy
ART_SCRIPT := res://addons/art_atelier
.PHONY: art-prepare art-index art-open art-check art-bench art-video art-live

art-prepare:
	@test -n "$(ART_GODOT)" || { echo 'Set GODOT_BIN to the Godot 4.7.2 executable'; exit 1; }
	@if ! test -f "$(CLIENT)/generated/maps.json" || ! test -d build/phase2-assets/textures || ! test -d build/phase2-assets/manifests; then $(MAKE) content OUT=build; fi
	"$(BLENDER_BIN)" --background --factory-startup --python-exit-code 1 --python production/generators/atelier.py
	tools/development/godot-check.sh "$(ART_GODOT)" --headless --path "$(CLIENT)" --import
	$(MAKE) art-index

art-index:
	"$(PYTHON_BIN)" tools/atelier/library.py
	$(ART_RUN) --resolution 200x200 --script $(ART_SCRIPT)/thumbnails.gd

art-open:
	@if ! test -f "$(ART_DIR)/library.json"; then $(MAKE) art-prepare; fi
	"$(ART_GODOT)" --path "$(CLIENT)" --resolution 1440x864 $(ART_SCRIPT)/workbench.tscn

art-check: art-index
	"$(PYTHON_BIN)" -m unittest discover -s tools/atelier -v
	$(ART_RUN) --resolution 1440x864 --script $(ART_SCRIPT)/check.gd -- --test
	$(ART_RUN) --script $(ART_SCRIPT)/field.gd -- --out="$(ART_DIR)/smoke" --controls

art-live: server-build
	"$(PYTHON_BIN)" tools/atelier/live.py --godot "$(ART_GODOT)" $(ART_LIVE_ARGS)

art-bench:
	@set -e; for spec in 'A 0 3 standard' 'B 1 3 standard' 'C 2 3 standard' 'crowd 0 50 standard' 'low 0 100 low'; do \
		set -- $$spec; $(ART_RUN) --script $(ART_SCRIPT)/field.gd -- --out="$(ART_DIR)/$$1" --preset=$$2 --units=$$3 --quality=$$4; \
	done
	$(ART_RUN) --resolution 1536x1024 --script $(ART_SCRIPT)/board.gd

ART_PRESET ?= 0
ART_CLIP ?= trial
art-video:
	@set -e; frames=$$(mktemp -d "$(ART_DIR)/movie.XXXXXX"); \
	xvfb-run -a tools/development/godot-check.sh "$(ART_GODOT)" --path "$(CLIENT)" --fixed-fps 24 --write-movie "$$frames/frame.png" --script $(ART_SCRIPT)/field.gd -- --record --preset=$(ART_PRESET); \
	"$(BLENDER_BIN)" --background --factory-startup -t 6 --python-exit-code 1 --python tools/warrior/encode_clip.py -- \
		--frames "$$frames" --audio "$$frames/frame.wav" --out "$(ART_DIR)/$(ART_CLIP).mp4" --fps 24 --width 960 --height 540

.PHONY: skills-sync skills-check
skills-sync:
	"$(PYTHON_BIN)" scripts/agent-skills/sync.py
skills-check:
	"$(PYTHON_BIN)" scripts/agent-skills/sync.py --check

.PHONY: balance
BALANCE_CONFIG ?= tools/balance/embermoon.json
balance:
	"$(PYTHON_BIN)" tools/balance/run.py --config "$(BALANCE_CONFIG)" --out "$(OUT)/balance" --go "$(GO_BIN)"

.PHONY: balance-experiment
BALANCE_EXPERIMENT ?= tools/balance/experiment.json
balance-experiment:
	"$(PYTHON_BIN)" tools/balance/run.py --config "$(BALANCE_CONFIG)" --experiment "$(BALANCE_EXPERIMENT)" --out "$(OUT)/balance/experiment" --go "$(GO_BIN)"

.PHONY: virtual-players
PLAYER_CONFIG ?= tools/balance/players.json
virtual-players:
	"$(PYTHON_BIN)" tools/balance/players.py --config "$(BALANCE_CONFIG)" --players "$(PLAYER_CONFIG)" --go "$(GO_BIN)" --out "$(OUT)/balance/players" $(PLAYER_ARGS)

.PHONY: virtual-players-stress
virtual-players-stress:
	"$(PYTHON_BIN)" tools/balance/players.py --config "$(BALANCE_CONFIG)" --players "$(PLAYER_CONFIG)" --experiment tools/balance/players_stress.json --go "$(GO_BIN)" --out "$(OUT)/balance/players-stress" $(PLAYER_ARGS)

.PHONY: balance-builds
balance-builds:
	"$(PYTHON_BIN)" tools/balance/builds.py --config "$(BALANCE_CONFIG)" --players "$(PLAYER_CONFIG)" --go "$(GO_BIN)" --out "$(OUT)/balance/builds" $(BUILD_ARGS)

.PHONY: balance-economy
balance-economy:
	"$(PYTHON_BIN)" tools/balance/economy.py --config "$(BALANCE_CONFIG)" --players "$(PLAYER_CONFIG)" --go "$(GO_BIN)" --out "$(OUT)/balance/economy" $(ECONOMY_ARGS)

.PHONY: balance-economy-supply
balance-economy-supply:
	"$(PYTHON_BIN)" tools/balance/economy.py --config "$(BALANCE_CONFIG)" --players "$(PLAYER_CONFIG)" --experiment tools/balance/economy_supply.json --go "$(GO_BIN)" --out "$(OUT)/balance/economy-supply" $(ECONOMY_ARGS)

.PHONY: balance-reforge
balance-reforge:
	"$(PYTHON_BIN)" tools/balance/reforge.py --go "$(GO_BIN)" --out "$(OUT)/balance/reforge" $(REFORGE_ARGS)

.PHONY: balance-legacy
balance-legacy:
	"$(PYTHON_BIN)" tools/balance/legacy.py --go "$(GO_BIN)" --out "$(OUT)/balance/legacy" $(LEGACY_ARGS)

.PHONY: balance-endgame
balance-endgame:
	"$(PYTHON_BIN)" tools/balance/endgame.py --go "$(GO_BIN)" --out "$(OUT)/balance/endgame" $(ENDGAME_ARGS)

.PHONY: balance-mechanic
balance-mechanic:
	"$(PYTHON_BIN)" tools/balance/mechanics.py --go "$(GO_BIN)" $(MECHANIC_ARGS)

.PHONY: balance-exclusive
balance-exclusive:
	"$(PYTHON_BIN)" tools/balance/exclusives.py --go "$(GO_BIN)" $(EXCLUSIVE_ARGS)

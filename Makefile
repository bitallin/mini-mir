GODOT_BIN ?= godot
BLENDER_BIN ?= blender
GO_BIN ?= go
PYTHON_BIN ?= .venv/bin/python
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
WEAK_NETWORK_ARGS ?=
WORLD_LOAD_ARGS ?=
WORLD_LOAD_POSTGRES_ARGS ?=
WORLDLOAD := $(abspath $(OUT)/bin/worldload)
PHASE7PROBE := $(abspath $(OUT)/bin/phase7probe)
ANDROID_JAVA ?= $(JAVA_HOME)
ANDROID_SDK ?= $(ANDROID_HOME)
ANDROID_TEMPLATES ?= $(HOME)/.local/share/godot/export_templates/4.7.2.stable
GRADLE_ARCHIVE ?=
CLIENT := apps/client
SERVER := $(abspath $(OUT)/bin/mini-legend-server)
SERVER_CONTENT := $(abspath $(OUT)/server-content/maps.json)
ASSET_DIR := $(CLIENT)/assets/generated
ASSET := $(ASSET_DIR)/phase0_beacon.glb
ASSET_REPORT := $(OUT)/assets/phase0_beacon.json
MAP_SCHEMA := shared/schemas/map.schema.json
MAPS ?= nightfall_ashroad crown_sanctum
GODOT_CHECK := tools/development/godot-check.sh "$(GODOT_BIN)"
PREVIEW_DIR := $(abspath $(OUT)/preview/$(RENDERER))

.PHONY: check doctor asset map-scene nightfall-assets phase2-assets phase2-asset-test phase2-preview phase2-3-preview phase2-4-preview phase2-change-cycle content content-test client-import client-check client-run client-online client-realm android-export-test android-pack-check android-debug server-build server-check server-run multiplayer-check multiplayer-touch-check persistence-check weak-network-check world-load world-load-postgres preview combat-check phase3-check growth-check phase4-check realm-check phase5-check phase6-e2e phase6-check phase7-e2e phase7-check phase7probe-build worldload-build
check: doctor content-test phase2-asset-test client-check android-export-test android-pack-check server-check multiplayer-check multiplayer-touch-check persistence-check weak-network-check

doctor:
	GODOT_BIN="$(GODOT_BIN)" BLENDER_BIN="$(BLENDER_BIN)" GO_BIN="$(GO_BIN)" PYTHON_BIN="$(PYTHON_BIN)" tools/development/check-env.sh

asset:
	"$(BLENDER_BIN)" --background --factory-startup --python-exit-code 1 --python production/generators/beacon.py -- \
		production/art/fixtures/beacon.json "$(ASSET)" "$(ASSET_REPORT)"

nightfall-assets:
	"$(PYTHON_BIN)" -m unittest discover -s production/art/phase2_preview -p 'test_*.py'
	@set -e; for entry in "nightfall:" "trial:--trial" "field:--trial --field"; do \
		mode="$${entry%%:*}"; \
		flags="$${entry#*:}"; \
		out="$(abspath $(OUT))/assets/phase2/$$mode"; \
		mkdir -p "$$out"; \
		"$(BLENDER_BIN)" --background --factory-startup --python-exit-code 1 \
			--python production/art/phase2_preview/build_nightfall.py -- "$$out" $$flags; \
	done
	"$(PYTHON_BIN)" production/art/phase2_preview/check-assets.py production/art/phase2_preview/assets.json \
		"$(abspath $(OUT))/assets/phase2/nightfall/waygate.asset.json" \
		"$(abspath $(OUT))/assets/phase2/trial/waygate.asset.json" \
		"$(abspath $(OUT))/assets/phase2/field/waygate.asset.json"
	"$(PYTHON_BIN)" production/art/phase2_preview/check-textures.py production/art/phase2_preview/textures.json
	"$(PYTHON_BIN)" production/art/phase2_preview/check-audio.py production/art/phase2_preview/audio.json
	"$(PYTHON_BIN)" production/art/phase2_preview/check-effects.py production/art/phase2_preview/effects.json

map-scene:
	mkdir -p "$(ASSET_DIR)/maps" "$(OUT)/phase2-map"
	for map in $(MAPS); do \
		"$(BLENDER_BIN)" --background --factory-startup --python-exit-code 1 --python production/generators/map_scene.py -- \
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
		--items content/items --growth content/growth \
		--skills content/skills --npcs content/npcs --quests content/quests --portals content/portals
	for map in $(MAPS); do \
		"$(PYTHON_BIN)" tools/content_pipeline/minimap.py "$(CLIENT)/generated/maps.json" "map.$$map" \
			"$(CLIENT)/generated/minimap_$$map.png" || exit 1; \
		cp "production/art/maps/$$map.json" "$(CLIENT)/generated/map_style_$$map.json"; \
	done
	cp production/art/maps/nightfall_ashroad.json "$(CLIENT)/generated/map_style.json"
	"$(PYTHON_BIN)" tools/content_pipeline/sync_runtime.py --repo-root . \
		--target "$(CLIENT)/assets/combat/audio" --manifest "$(CLIENT)/generated/combat_audio.json"

content-test:
	"$(PYTHON_BIN)" -m unittest discover -s tools/content_pipeline

client-import: content
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --import

client-check: client-import
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/phase0_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/assets_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/maps_smoke.gd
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

# Local practice scene, separate from the persistent world and the art stills.
.PHONY: trial-build trial-play trial-check
TRIAL_DIR := $(abspath $(OUT)/trial)
trial-build:
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" build -trimpath -o "$(TRIAL_DIR)/nightfall" ./cmd/nightfall
	BLENDER_BIN="$(BLENDER_BIN)" GODOT_BIN="$(GODOT_BIN)" PYTHON_BIN="$(PYTHON_BIN)" production/art/phase2_preview/capture.sh "$(TRIAL_DIR)" trial

trial-play: trial-build
	"$(TRIAL_DIR)/nightfall" "$(GODOT_BIN)" --path "$(TRIAL_DIR)/project" -- nightfall

trial-check: trial-build
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test -race ./cmd/nightfall
	tools/development/godot-check.sh "$(TRIAL_DIR)/nightfall" "$(GODOT_BIN)" --path "$(TRIAL_DIR)/project" --headless --max-fps 60 -- nightfall --check-trial

# Two hunting waves and an elite, using the same isolated trial service.
.PHONY: field-build field-play field-check field-auto-check field-potion-check field-loop-check field-takeover-check field-danger-check field-flash-check field-shake-check field-settings-check field-footstep-check sfx-check
FIELD_DIR := $(abspath $(OUT)/field)
field-build:
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" build -trimpath -o "$(FIELD_DIR)/nightfall" ./cmd/nightfall
	BLENDER_BIN="$(BLENDER_BIN)" GODOT_BIN="$(GODOT_BIN)" PYTHON_BIN="$(PYTHON_BIN)" production/art/phase2_preview/capture.sh "$(FIELD_DIR)" field

field-play: field-build
	"$(FIELD_DIR)/nightfall" --field "$(GODOT_BIN)" --path "$(FIELD_DIR)/project" -- nightfall

field-check: field-build
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test -race ./cmd/nightfall
	tools/development/godot-check.sh "$(FIELD_DIR)/nightfall" --field "$(GODOT_BIN)" --path "$(FIELD_DIR)/project" --headless --max-fps 60 -- nightfall --check-trial

# Auto-battle toggle study on the single-seat field trial.
field-auto-check: field-build
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test -race ./cmd/nightfall
	tools/development/godot-check.sh "$(FIELD_DIR)/nightfall" --field "$(GODOT_BIN)" --path "$(FIELD_DIR)/project" --headless --max-fps 60 -- nightfall --check-trial --auto-check

# Healing potion study on the single-seat field trial.
field-potion-check: field-build
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test -race ./cmd/nightfall
	tools/development/godot-check.sh "$(FIELD_DIR)/nightfall" --field "$(GODOT_BIN)" --path "$(FIELD_DIR)/project" --headless --max-fps 60 -- nightfall --check-trial --potion-check

# Auto-battle retry countdown and next-round study.
field-loop-check: field-build
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test -race ./cmd/nightfall
	tools/development/godot-check.sh "$(FIELD_DIR)/nightfall" --field "$(GODOT_BIN)" --path "$(FIELD_DIR)/project" --headless --max-fps 60 -- nightfall --check-trial --loop-check

# Manual takeover study for the auto-battle toggle.
field-takeover-check: field-build
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test -race ./cmd/nightfall
	tools/development/godot-check.sh "$(FIELD_DIR)/nightfall" --field "$(GODOT_BIN)" --path "$(FIELD_DIR)/project" --headless --max-fps 60 -- nightfall --check-trial --takeover-check

# Low-life and hurt/death vignette check on the single-seat field trial.
field-danger-check: field-build
	rm -f "$(abspath $(OUT))/field/feedback-default.cfg"
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test -race ./cmd/nightfall
	MINI_LEGEND_FEEDBACK_CONFIG="$(abspath $(OUT))/field/feedback-default.cfg" tools/development/godot-check.sh "$(FIELD_DIR)/nightfall" --field "$(GODOT_BIN)" --path "$(FIELD_DIR)/project" --headless --max-fps 60 -- nightfall --check-trial --danger-check

# Same danger run with reduced-flash preference saved (hurt flash and pulse off).
field-flash-check: field-build
	printf '[feedback]\nreduce_flash=true\n' > "$(abspath $(OUT))/field/feedback-flash.cfg"
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test -race ./cmd/nightfall
	MINI_LEGEND_FEEDBACK_CONFIG="$(abspath $(OUT))/field/feedback-flash.cfg" tools/development/godot-check.sh "$(FIELD_DIR)/nightfall" --field "$(GODOT_BIN)" --path "$(FIELD_DIR)/project" --headless --max-fps 60 -- nightfall --check-trial --danger-check

# Same danger run with screen shake disabled (reduced motion preference).
field-shake-check: field-build
	printf '[feedback]\nreduce_flash=false\nscreen_shake=false\n' > "$(abspath $(OUT))/field/feedback-shake.cfg"
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test -race ./cmd/nightfall
	MINI_LEGEND_FEEDBACK_CONFIG="$(abspath $(OUT))/field/feedback-shake.cfg" tools/development/godot-check.sh "$(FIELD_DIR)/nightfall" --field "$(GODOT_BIN)" --path "$(FIELD_DIR)/project" --headless --max-fps 60 -- nightfall --check-trial --danger-check

# Audio/accessibility settings modal check: gear access, SFX/UI volume, reduced flash and persistence.
field-settings-check: field-build
	rm -f "$(abspath $(OUT))/field/settings-test.cfg" "$(abspath $(OUT))/field/feedback-test.cfg"
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test -race ./cmd/nightfall
	MINI_LEGEND_AUDIO_CONFIG="$(abspath $(OUT))/field/settings-test.cfg" \
	MINI_LEGEND_FEEDBACK_CONFIG="$(abspath $(OUT))/field/feedback-test.cfg" \
	tools/development/godot-check.sh "$(FIELD_DIR)/nightfall" --field "$(GODOT_BIN)" --path "$(FIELD_DIR)/project" --headless --max-fps 60 -- nightfall --check-trial --settings-check

# Footstep surface check: stone road and grass verge steps, silence while idle.
field-footstep-check: field-build
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test -race ./cmd/nightfall
	tools/development/godot-check.sh "$(FIELD_DIR)/nightfall" --field "$(GODOT_BIN)" --path "$(FIELD_DIR)/project" --headless --max-fps 60 -- nightfall --check-trial --footstep-check

# Sound feedback check: SFX/UI clips and buses, snapshot event diff in the built project.
sfx-check: field-build
	tools/development/godot-check.sh "$(GODOT_BIN)" --headless --path "$(FIELD_DIR)/project" --script res://sfx_check.gd

# Both clients use the same field asset. In practice mode seat two runs headless.
.PHONY: duo-play duo-manual duo-check
duo-play: field-build
	"$(FIELD_DIR)/nightfall" --assist "$(GODOT_BIN)" --path "$(FIELD_DIR)/project" -- nightfall --quality=low

duo-manual: field-build
	"$(FIELD_DIR)/nightfall" --duo "$(GODOT_BIN)" --path "$(FIELD_DIR)/project" -- nightfall --quality=low

duo-check: field-build
	cd apps/server && GOTOOLCHAIN=go1.27.5 "$(GO_BIN)" test -race ./cmd/nightfall
	tools/development/godot-check.sh "$(FIELD_DIR)/nightfall" --duo "$(GODOT_BIN)" --path "$(FIELD_DIR)/project" --headless --max-fps 60 -- nightfall --check-trial

# Local two-seat progression. Validation always uses a disposable database.
.PHONY: career-play career-manual career-check
CAREER := python3 tools/development/nightfall-career.py "$(FIELD_DIR)" --godot "$(GODOT_BIN)" --go "$(GO_BIN)"
career-play: field-build
	$(CAREER)

career-manual: field-build
	$(CAREER) --manual

career-check: field-build
	$(CAREER) --check

# Optional profession study. Uses its own two-seat save.
.PHONY: classes-play classes-manual classes-check
classes-play: field-build
	$(CAREER) --classes

classes-manual: field-build
	$(CAREER) --classes --manual

.PHONY: hud-check
hud-check: field-build
	@set -e; for viewport in 960x540 1170x540 1200x540; do \
		for inset in "" --notch-left --notch-right; do \
			tools/development/godot-check.sh "$(GODOT_BIN)" --path "$(FIELD_DIR)/project" --headless --resolution "$$viewport" -- nightfall --check-hud --hud-size="$$viewport" $$inset; \
		done; \
	done

classes-check: hud-check
	$(CAREER) --classes --check

# Phase 2 local gate (no physical device).
.PHONY: phase2-check
phase2-check:
	tools/development/phase2-check.sh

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

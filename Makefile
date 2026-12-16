GODOT_BIN ?= godot
BLENDER_BIN ?= blender
GO_BIN ?= go
PYTHON_BIN ?= .venv/bin/python
RENDERER ?= gl_compatibility
OUT ?= build
SERVER_ADDR ?= 127.0.0.1:8080
WORLD_URL ?= ws://127.0.0.1:8080/world
MULTIPLAYER_ARGS ?=
PERSISTENCE_ARGS ?=
WEAK_NETWORK_ARGS ?=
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
GODOT_CHECK := tools/development/godot-check.sh "$(GODOT_BIN)"
PREVIEW_DIR := $(abspath $(OUT)/preview/$(RENDERER))

.PHONY: check doctor asset map-scene content content-test phase2-assets phase2-asset-test phase2-preview phase2-3-preview phase2-4-preview phase2-change-cycle client-import client-check client-run client-online android-export-test android-pack-check android-debug server-build server-check server-run multiplayer-check multiplayer-touch-check persistence-check weak-network-check preview
check: doctor content-test phase2-asset-test client-check android-export-test android-pack-check server-check multiplayer-check multiplayer-touch-check persistence-check weak-network-check

doctor:
	GODOT_BIN="$(GODOT_BIN)" BLENDER_BIN="$(BLENDER_BIN)" GO_BIN="$(GO_BIN)" PYTHON_BIN="$(PYTHON_BIN)" tools/development/check-env.sh

asset:
	"$(BLENDER_BIN)" --background --factory-startup --python-exit-code 1 --python production/generators/beacon.py -- \
		production/art/fixtures/beacon.json "$(ASSET)" "$(ASSET_REPORT)"

map-scene:
	mkdir -p "$(ASSET_DIR)/maps" "$(OUT)/phase2-map"
	"$(BLENDER_BIN)" --background --factory-startup --python-exit-code 1 --python production/generators/map_scene.py -- \
		content/maps/mossgate_border.json production/art/maps/mossgate_border.json \
		"$(ASSET_DIR)/maps/mossgate_border.glb" "$(OUT)/phase2-map/scene-report.json"

content: asset phase2-assets map-scene
	mkdir -p "$(OUT)/content-manifests"
	rm -f "$(OUT)/content-manifests/"*.json
	cp "$(ASSET_REPORT)" "$(OUT)/content-manifests/"
	cp "$(OUT)/phase2-assets/manifests/"*.json "$(OUT)/content-manifests/"
	"$(PYTHON_BIN)" tools/content_pipeline/build_maps.py "$(MAP_SCHEMA)" content/maps "$(OUT)/content-manifests" "$(ASSET_DIR)" \
		"$(CLIENT)/generated/maps.json" "$(OUT)/server-content/maps.json"

content-test:
	"$(PYTHON_BIN)" -m unittest discover -s tools/content_pipeline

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

phase2-4-preview: client-import
	RENDERER="$(RENDERER)" GODOT_BIN="$(GODOT_BIN)" BLENDER_BIN="$(BLENDER_BIN)" PYTHON_BIN="$(abspath $(PYTHON_BIN))" \
		xvfb-run -a -s '-screen 0 1280x800x24' production/art/phase2_4/capture.sh "$(OUT)/phase2-4-preview"

phase2-change-cycle:
	"$(PYTHON_BIN)" tools/asset_pipeline/change_cycle.py --blender "$(BLENDER_BIN)" --godot "$(GODOT_BIN)" --out "$(OUT)/phase2-assets/change-cycle"

client-import: content phase2-assets
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --import

client-check: client-import
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/phase0_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/assets_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/maps_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/touch_move_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --script res://tests/mobile_entry_smoke.gd
	$(GODOT_CHECK) --headless --path "$(CLIENT)" --quit-after 3

client-run: client-import
	"$(GODOT_BIN)" --path "$(CLIENT)"

client-online: client-import
	"$(GODOT_BIN)" --path "$(CLIENT)" res://world/online_world.tscn -- --world-url "$(WORLD_URL)"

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

server-run: content server-build
	"$(SERVER)" -addr "$(SERVER_ADDR)" -content "$(SERVER_CONTENT)"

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

preview: client-import
	mkdir -p "$(PREVIEW_DIR)"
	$(GODOT_CHECK) --path "$(CLIENT)" --rendering-method "$(RENDERER)" --audio-driver Dummy \
		--resolution 960x540 --write-movie "$(PREVIEW_DIR)/frame.png" --fixed-fps 30 --quit-after 3
	test -s "$(PREVIEW_DIR)/frame00000002.png"

.PHONY: postgres-check
postgres-check:
	tools/development/postgres-check.sh

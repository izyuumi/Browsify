# `make` renders the App Store preview from source. See README.md.
OUT ?= /tmp/coder-browsify/browsify-motion-preview.mp4
# Recipes read OUT from the environment, because Make splits paths that contain spaces.
export OUT
SHELL := /bin/bash
APP := ../../../Browsify
APP_SOURCES := $(filter-out $(APP)/BrowsifyApp.swift,$(wildcard $(APP)/*.swift $(APP)/*/*.swift))
B := build
ICON := $(B)/Icon.app
# Frames render in parallel parts: 5 × 153 = 765 frames = 25.5 s at 30 fps.
SEGMENTS := $(patsubst %,$(B)/part-%.mkv,000 153 306 459 612)

.DELETE_ON_ERROR:
.PHONY: all ui stills

all:
	@$(MAKE) --no-print-directory -j5 $(B)/preview.mp4
	mkdir -p "$$(dirname "$$OUT")"
	cp $(B)/preview.mp4 "$$OUT"

# This Makefile holds the build, capture, frame and encode settings, so a change to it rebuilds everything.
$(ICON)/Contents/Info.plist $(B)/capture $(B)/ui/.done $(B)/film $(SEGMENTS) $(B)/audio.wav $(B)/preview.mp4: Makefile

# A stub bundle, so macOS renders the current app icon exactly as it does in the Dock. The paths are
# absolute because concurrent actool runs share a daemon that resolves relative ones in either folder.
$(ICON)/Contents/Info.plist: $(APP)/AppIcon.icon/icon.json $(wildcard $(APP)/AppIcon.icon/Assets/*)
	mkdir -p $(ICON)/Contents/Resources $(ICON)/Contents/MacOS
	cp /usr/bin/true $(ICON)/Contents/MacOS/Icon
	xcrun actool "$(CURDIR)/$(APP)/AppIcon.icon" --compile "$(CURDIR)/$(ICON)/Contents/Resources" --app-icon AppIcon --platform macosx \
	  --minimum-deployment-target 14.0 --output-partial-info-plist "$(CURDIR)/$@" > $(B)/actool.log
	plutil -insert CFBundleExecutable -string Icon $@
	plutil -insert CFBundlePackageType -string APPL $@
	plutil -insert CFBundleIdentifier -string to.yumi.Browsify.PreviewIcon $@

# The app's own sources, unmodified except that its @main yields to the harness's.
$(B)/capture: Capture.swift Story.swift $(APP_SOURCES) $(APP)/BrowsifyApp.swift
	mkdir -p $(B)
	sed 's/^@main$$//' $(APP)/BrowsifyApp.swift > $(B)/BrowsifyApp.swift
	swiftc -suppress-warnings -parse-as-library -D DEBUG -swift-version 5 -default-isolation MainActor \
	  -o $@ Capture.swift Story.swift $(B)/BrowsifyApp.swift $(APP_SOURCES)

# DemoData names its preferences after the bundle identifier. A throwaway bundle per run keeps
# concurrent captures apart, and the trap removes its preferences even if the capture crashes.
$(B)/ui/.done: $(B)/capture $(ICON)/Contents/Info.plist
	mkdir -p $(@D)
	id=to.yumi.Browsify.PreviewCapture.$$(uuidgen); run=$$(mktemp -d $(B)/run.XXXXXX); \
	trap 'for domain in "$$id" "$$id.DemoData"; do defaults delete "$$domain" 2> /dev/null; \
	  rm -f "$$HOME/Library/Preferences/$$domain.plist"; done; rm -rf "$$run"' EXIT; \
	mkdir -p "$$run/Capture.app/Contents/MacOS" && cp $(B)/capture "$$run/Capture.app/Contents/MacOS/" && \
	plutil -create xml1 "$$run/Capture.app/Contents/Info.plist" && \
	plutil -insert CFBundleIdentifier -string "$$id" "$$run/Capture.app/Contents/Info.plist" && \
	plutil -insert CFBundleExecutable -string capture "$$run/Capture.app/Contents/Info.plist" && \
	plutil -insert CFBundlePackageType -string APPL "$$run/Capture.app/Contents/Info.plist" && \
	"$$run/Capture.app/Contents/MacOS/capture" $(@D) $(ICON) --demo-data 2> $(B)/capture.log || { tail -20 $(B)/capture.log; exit 1; }
	touch $@

ui: $(B)/ui/.done

$(B)/film: Film.swift Soundtrack.swift Story.swift
	mkdir -p $(B)
	swiftc -O -parse-as-library -swift-version 5 -default-isolation MainActor -o $@ $(filter %.swift,$^)

$(B)/part-%.mkv: $(B)/film $(B)/ui/.done
	set -o pipefail; $(B)/film $(B)/ui frames $* 153 | ffmpeg -v error -y -f rawvideo -pix_fmt bgra -s 1920x1080 -r 30 -i - \
	  -c:v libx264rgb -preset ultrafast -qp 0 $@

$(B)/audio.wav: $(B)/film
	$(B)/film $(B)/ui audio $@

# App Store Connect: H.264 High 4.0, 10-12 Mbps, 30 fps, 256 kbps stereo AAC. Light grain stops gradient banding.
VIDEO := -vf "noise=alls=3:allf=t,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p,setparams=color_primaries=bt709:color_trc=bt709" \
  -c:v libx264 -preset medium -profile:v high -level:v 4.0 -b:v 11M -maxrate 12M -bufsize 12M -g 60 \
  -colorspace bt709 -color_primaries bt709 -color_trc bt709 -color_range tv -passlogfile $(B)/x264

$(B)/preview.mp4: $(SEGMENTS) $(B)/audio.wav
	printf "file '%s'\n" $(notdir $(SEGMENTS)) > $(B)/parts.txt
	ffmpeg -v error -y -f concat -i $(B)/parts.txt $(VIDEO) -pass 1 -an -f null -
	ffmpeg -v error -y -f concat -i $(B)/parts.txt -i $(B)/audio.wav $(VIDEO) -pass 2 \
	  -c:a aac_at -aac_at_mode cbr -b:a 256k -ar 48000 -ac 2 -movflags +faststart $@
	ffprobe -v error -show_entries format=duration,size,bit_rate:stream=codec_name,profile,level,width,height,pix_fmt,field_order,r_frame_rate,sample_rate,channels,bit_rate -of compact $@

# `make stills T="1 2.5"` draws single frames into build/stills for review.
stills: $(B)/film $(B)/ui/.done
	mkdir -p $(B)/stills
	$(B)/film $(B)/ui stills $(B)/stills $(T)

# `make` renders the App Store preview from source. See README.md.
OUT ?= /tmp/coder-browsify/browsify-motion-preview.mp4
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
	@$(MAKE) --no-print-directory -j5 $(OUT)

# A stub bundle, so macOS renders the current app icon exactly as it does in the Dock.
$(ICON)/Contents/Info.plist: $(APP)/AppIcon.icon/icon.json $(wildcard $(APP)/AppIcon.icon/Assets/*)
	mkdir -p $(ICON)/Contents/Resources $(ICON)/Contents/MacOS
	cp /usr/bin/true $(ICON)/Contents/MacOS/Icon
	xcrun actool $(APP)/AppIcon.icon --compile $(ICON)/Contents/Resources --app-icon AppIcon --platform macosx \
	  --minimum-deployment-target 14.0 --output-partial-info-plist $@ > $(B)/actool.log
	plutil -insert CFBundleExecutable -string Icon $@
	plutil -insert CFBundlePackageType -string APPL $@
	plutil -insert CFBundleIdentifier -string to.yumi.Browsify.PreviewIcon $@

# The app's own sources, unmodified except that its @main yields to the harness's.
$(B)/capture: Capture.swift Story.swift $(APP_SOURCES) $(APP)/BrowsifyApp.swift
	mkdir -p $(B)
	sed 's/^@main$$//' $(APP)/BrowsifyApp.swift > $(B)/BrowsifyApp.swift
	swiftc -suppress-warnings -parse-as-library -D DEBUG -swift-version 5 -default-isolation MainActor \
	  -o $@ Capture.swift Story.swift $(B)/BrowsifyApp.swift $(APP_SOURCES)

$(B)/ui/.done: $(B)/capture $(ICON)/Contents/Info.plist
	mkdir -p $(@D)
	$(B)/capture $(@D) $(ICON) --demo-data 2> $(B)/capture.log || { tail -20 $(B)/capture.log; exit 1; }
	touch $@

ui: $(B)/ui/.done

$(B)/film: Film.swift Soundtrack.swift Story.swift
	mkdir -p $(B)
	swiftc -O -parse-as-library -swift-version 5 -default-isolation MainActor -o $@ $^

$(B)/part-%.mkv: $(B)/film $(B)/ui/.done
	set -o pipefail; $(B)/film $(B)/ui frames $* 153 | ffmpeg -v error -y -f rawvideo -pix_fmt bgra -s 1920x1080 -r 30 -i - \
	  -c:v libx264rgb -preset ultrafast -qp 0 $@

$(B)/audio.wav: $(B)/film
	$(B)/film $(B)/ui audio $@

# App Store Connect: H.264 High 4.0, 10-12 Mbps, 30 fps, 256 kbps stereo AAC. Light grain stops gradient banding.
VIDEO := -vf "noise=alls=3:allf=t,scale=out_color_matrix=bt709:out_range=tv,format=yuv420p,setparams=color_primaries=bt709:color_trc=bt709" \
  -c:v libx264 -preset medium -profile:v high -level:v 4.0 -b:v 11M -maxrate 12M -bufsize 12M -g 60 \
  -colorspace bt709 -color_primaries bt709 -color_trc bt709 -color_range tv -passlogfile $(B)/x264

$(OUT): $(SEGMENTS) $(B)/audio.wav
	mkdir -p $(@D)
	printf "file '%s'\n" $(notdir $(SEGMENTS)) > $(B)/parts.txt
	ffmpeg -v error -y -f concat -i $(B)/parts.txt $(VIDEO) -pass 1 -an -f null -
	ffmpeg -v error -y -f concat -i $(B)/parts.txt -i $(B)/audio.wav $(VIDEO) -pass 2 \
	  -c:a aac_at -aac_at_mode cbr -b:a 256k -ar 48000 -ac 2 -movflags +faststart $@
	ffprobe -v error -show_entries format=duration,size,bit_rate:stream=codec_name,profile,level,width,height,pix_fmt,field_order,r_frame_rate,sample_rate,channels,bit_rate -of compact $@

# `make stills T="1 2.5"` draws single frames into build/stills for review.
stills: $(B)/film $(B)/ui/.done
	mkdir -p $(B)/stills
	$(B)/film $(B)/ui stills $(B)/stills $(T)

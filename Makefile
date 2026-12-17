WLA     ?= wla-65816
WLALINK ?= wlalink

all: build/town.sfc

build/assets/.stamp: tools/gen_assets.py
	mkdir -p build/assets
	python3 tools/gen_assets.py build/assets
	touch $@

build/main.o: src/main.asm build/assets/.stamp
	$(WLA) -o $@ $<

build/town.sfc: build/main.o link.txt
	$(WLALINK) -r link.txt $@

clean:
	rm -rf build

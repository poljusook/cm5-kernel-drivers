# Out-of-tree kernel modules for Raspberry Pi CM5 (Debian 13 trixie, arm64).
#
#   make                  build all modules in modules/ (in the cross container)
#   make M=hello          build one module
#   make deploy [M=...]   copy .ko to the board, install in /lib/modules/<ver>/extra, depmod
#   make load M=hello     deploy, then (re)load the module and show dmesg
#   make image            (re)build the cross-build docker image
#   make shell            shell inside the cross container
#   make clean
#
# Device tree overlays (overlays/<name>-overlay.dts -> build/overlays/<name>.dtbo):
#   make dtbo                 build all overlays
#   make dt-load OV=name      apply an overlay at runtime (until reboot)
#   make dt-unload OV=name    remove a runtime overlay
#   make dt-install OV=name   install to /boot/firmware/overlays, add dtoverlay= to config.txt
#   make dt-uninstall OV=name remove both again
#
# Board access is set in local.mk (not in git), see local.mk.example.

-include local.mk

KVER      ?= 6.18.65+rpt-rpi-2712
IMAGE     ?= cm5-kbuild:6.18.65-rpt1
BOARD     ?=
SSH_KEY   ?= $(HOME)/.ssh/id_ed25519

MODULES   := $(if $(M),$(M),$(notdir $(wildcard modules/*)))
OVERLAYS  := $(patsubst overlays/%-overlay.dts,%,$(wildcard overlays/*-overlay.dts))
FWDIR     := /boot/firmware
KDIR      := /usr/src/linux-headers-$(KVER)
SSH_OPTS  := -i $(SSH_KEY) -o BatchMode=yes
DOCKER    := docker run --rm -u $(shell id -u):$(shell id -g) \
             -v $(CURDIR):/src -w /src $(IMAGE)

.PHONY: all clean image shell deploy load dtbo dt-load dt-unload dt-install dt-uninstall board-check ov-check
all:
	@for m in $(MODULES); do \
	    echo "=== $$m"; \
	    $(DOCKER) make -C $(KDIR) M=/src/modules/$$m modules || exit 1; \
	done

clean:
	@for m in $(MODULES); do $(DOCKER) make -C $(KDIR) M=/src/modules/$$m clean; done
	rm -rf build

# cpp resolves #include <dt-bindings/...> from the kernel headers; dtc -@ keeps
# the symbols that the firmware/dtoverlay need to apply the overlay.
dtbo:
	@mkdir -p build/overlays
	@for o in $(OVERLAYS); do \
	    echo "=== $$o.dtbo"; \
	    $(DOCKER) sh -c "cpp -nostdinc -undef -x assembler-with-cpp -P \
	        -I \$$KDIR/include -I /usr/src/linux-headers-$(KVER:-rpi-2712=-common-rpi)/include \
	        overlays/$$o-overlay.dts | \
	        dtc -@ -q -I dts -O dtb -o build/overlays/$$o.dtbo -" || exit 1; \
	done

board-check:
	@test -n "$(BOARD)" || { echo "set BOARD=user@host (in local.mk or on the command line)"; exit 1; }

ov-check:
	@test -n "$(OV)" || { echo "usage: make $(MAKECMDGOALS) OV=<overlay>  ($(OVERLAYS))"; exit 1; }

dt-load: ov-check board-check dtbo
	scp $(SSH_OPTS) build/overlays/$(OV).dtbo $(BOARD):/tmp/
	ssh $(SSH_OPTS) $(BOARD) 'sudo dtoverlay -d /tmp $(OV) && sudo dtoverlay -l; sudo dmesg | tail -5'

dt-unload: ov-check board-check
	ssh $(SSH_OPTS) $(BOARD) 'sudo dtoverlay -r $(OV) && sudo dtoverlay -l'

dt-install: ov-check board-check dtbo
	scp $(SSH_OPTS) build/overlays/$(OV).dtbo $(BOARD):/tmp/
	ssh $(SSH_OPTS) $(BOARD) 'sudo install -m 0644 /tmp/$(OV).dtbo $(FWDIR)/overlays/ && \
	    { grep -qx "dtoverlay=$(OV)" $(FWDIR)/config.txt || \
	      printf "\n[all]\ndtoverlay=$(OV)\n" | sudo tee -a $(FWDIR)/config.txt >/dev/null; } && \
	    echo "installed, reboot to apply:" && grep -n "dtoverlay=$(OV)" $(FWDIR)/config.txt'

dt-uninstall: ov-check board-check
	ssh $(SSH_OPTS) $(BOARD) 'sudo sed -i "/^dtoverlay=$(OV)\$$/d" $(FWDIR)/config.txt && sudo rm -f $(FWDIR)/overlays/$(OV).dtbo'

image:
	docker build -t $(IMAGE) docker

shell:
	docker run --rm -it -u $(shell id -u):$(shell id -g) -v $(CURDIR):/src -w /src $(IMAGE) bash

deploy: board-check all
	ssh $(SSH_OPTS) $(BOARD) 'test "$$(uname -r)" = "$(KVER)" || { echo "board runs $$(uname -r), modules built for $(KVER)"; exit 1; }'
	scp $(SSH_OPTS) $(foreach m,$(MODULES),modules/$(m)/*.ko) $(BOARD):/tmp/
	ssh $(SSH_OPTS) $(BOARD) 'sudo install -D -m 0644 -t /lib/modules/$(KVER)/extra $(foreach m,$(MODULES),$(addprefix /tmp/,$(notdir $(wildcard modules/$(m)/*.ko)))) && sudo depmod -a $(KVER)'

load: deploy
	@test -n "$(M)" || { echo "usage: make load M=<module>"; exit 1; }
	ssh $(SSH_OPTS) $(BOARD) 'sudo modprobe -r $(M) 2>/dev/null; sudo modprobe $(M) && lsmod | grep -w $(M); sudo dmesg | tail -5'

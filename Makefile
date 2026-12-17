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
# Board access is set in local.mk (not in git), see local.mk.example.

-include local.mk

KVER      ?= 6.18.65+rpt-rpi-2712
IMAGE     ?= cm5-kbuild:6.18.65-rpt1
BOARD     ?=
SSH_KEY   ?= $(HOME)/.ssh/id_ed25519

MODULES   := $(if $(M),$(M),$(notdir $(wildcard modules/*)))
KDIR      := /usr/src/linux-headers-$(KVER)
SSH_OPTS  := -i $(SSH_KEY) -o BatchMode=yes
DOCKER    := docker run --rm -u $(shell id -u):$(shell id -g) \
             -v $(CURDIR):/src -w /src $(IMAGE)

.PHONY: all clean image shell deploy load
all:
	@for m in $(MODULES); do \
	    echo "=== $$m"; \
	    $(DOCKER) make -C $(KDIR) M=/src/modules/$$m modules || exit 1; \
	done

clean:
	@for m in $(MODULES); do $(DOCKER) make -C $(KDIR) M=/src/modules/$$m clean; done

image:
	docker build -t $(IMAGE) docker

shell:
	docker run --rm -it -u $(shell id -u):$(shell id -g) -v $(CURDIR):/src -w /src $(IMAGE) bash

deploy: all
	@test -n "$(BOARD)" || { echo "set BOARD=user@host (in local.mk or on the command line)"; exit 1; }
	ssh $(SSH_OPTS) $(BOARD) 'test "$$(uname -r)" = "$(KVER)" || { echo "board runs $$(uname -r), modules built for $(KVER)"; exit 1; }'
	scp $(SSH_OPTS) $(foreach m,$(MODULES),modules/$(m)/*.ko) $(BOARD):/tmp/
	ssh $(SSH_OPTS) $(BOARD) 'sudo install -D -m 0644 -t /lib/modules/$(KVER)/extra $(foreach m,$(MODULES),$(addprefix /tmp/,$(notdir $(wildcard modules/$(m)/*.ko)))) && sudo depmod -a $(KVER)'

load: deploy
	@test -n "$(M)" || { echo "usage: make load M=<module>"; exit 1; }
	ssh $(SSH_OPTS) $(BOARD) 'sudo modprobe -r $(M) 2>/dev/null; sudo modprobe $(M) && lsmod | grep -w $(M); sudo dmesg | tail -5'

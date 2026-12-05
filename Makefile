SHELL := /usr/bin/bash
.ONESHELL:
.SHELLFLAGS := -euo pipefail -c

export TARGET ?= x86_64-elf
export JOBS ?= $(shell echo $$(($$(nproc) + 1)))
export VERIFY_SIG ?= 1

export BINUTILS_VER ?= latest
export GCC_VER ?= latest
export BINUTILS_ARGS ?= --with-sysroot --disable-nls --disable-werror --enable-default-execstack=no
export GCC_ARGS ?= --disable-nls --enable-languages=c,c++ --without-headers --enable-initfini-array --disable-hosted-libstdcxx

export ROOT := $(CURDIR)
export WORKSPACE := $(ROOT)/workspace
export SCRIPTS_DIR := $(ROOT)/scripts
export BUILD_DIR := $(WORKSPACE)/src

GNU_KEYS := $(ROOT)/packaging/gnu-keys.asc

.PHONY: all fetch build clean distclean

all: fetch build clean

fetch:
	@if [[ "$(VERIFY_SIG)" == "1" && -f "$(GNU_KEYS)" ]]; then
		gpg --quiet --batch --import "$(GNU_KEYS)" || {
			printf "[make][ERR] Failed to import GPG keys from %s\n" "$(GNU_KEYS)" >&2
			exit 1
		}
	fi
	@$(SHELL) "$(SCRIPTS_DIR)/01-fetch.sh"

build:
	@$(SHELL) "$(SCRIPTS_DIR)/02-build.sh"

clean:
	@rm -rf "$(BUILD_DIR)"

distclean:
	@rm -rf "$(WORKSPACE)"

# src/    the book: .org pages, images, styles, fonts, plotting code
# build/  intermediate files: PNGs converted for LaTeX, the .tex and its aux files
# dist/   the result: the online book (web.el) and the printed one (book.el)
#
# NAME is book.org's #+EXPORT_FILE_NAME, the name of both the HTML and the PDF
NAME := $(shell sed -n 's/^\#+EXPORT_FILE_NAME: *//p' src/book.org)
PLOTS := $(patsubst src/%.webp,build/%.png,$(wildcard src/*.webp))

all: web pdf

web:
	emacs --batch --eval '(package-initialize)' --load web.el --eval '(org-publish "book" t)'

pdf: dist/$(NAME).pdf

# The Python environment the code blocks run in (book.org's file variables)
# (.venv/bin/python is a link to the system's Python, so a stamp file marks
# the install)
venv: .venv/installed
.venv/installed: requirements.txt
	python3 -m venv .venv
	.venv/bin/python -m pip install -q -r requirements.txt
	touch $@

# LaTeX reads no WebP: each plot is converted to PNG for the print version
build/%.png: src/%.webp .venv/installed | build
	.venv/bin/python -c 'import sys; from PIL import Image; Image.open(sys.argv[1]).save(sys.argv[2])' $< $@

build dist:
	mkdir -p $@

build/$(NAME).tex: src/book.org book.el $(wildcard local.el) | build
	emacs --batch --eval '(package-initialize)' --load book.el --eval '(book-export)'

build/$(NAME).pdf: build/$(NAME).tex book-preamble.tex fonts.tex $(wildcard local.tex) $(PLOTS)
	cd build && latexmk -lualatex -interaction=nonstopmode -halt-on-error $(NAME).tex

dist/$(NAME).pdf: build/$(NAME).pdf | dist
	cp $< $@

# Copy dist/ wherever the book is published from: make install DEST=dir
install: all
	@test -n "$(DEST)" || { echo "usage: make install DEST=<directory>"; exit 1; }
	mkdir -p $(DEST)
	rsync -a --delete dist/ $(DEST)/

clean:
	rm -rf build dist

.PHONY: all web pdf venv install clean

# A book's own rules, prerequisites and settings (DEST, say), if any
-include local.mk

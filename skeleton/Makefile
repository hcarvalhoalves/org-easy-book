# src/    the book: .org pages, images, styles, fonts, plotting code
# build/  intermediate files: PNGs converted for LaTeX, the .tex and its aux files
# dist/   the result: the web page with the files it uses, and the PDF
#
# The exports are org-easy-book's (Emacs package): C-c C-e B in Emacs does
# the same. EMACSFLAGS="-L dir" uses a copy of the package not installed.
EMACS ?= emacs
BOOK = $(EMACS) --batch $(EMACSFLAGS) --eval '(package-initialize)' -l org-easy-book -f

all:
	$(BOOK) org-easy-book-build

web:
	$(BOOK) org-easy-book-web

pdf:
	$(BOOK) org-easy-book-pdf

# The Python environment the code blocks run in (book.org's file variables)
# (.venv/bin/python is a link to the system's Python, so a stamp file marks
# the install)
venv: .venv/installed
.venv/installed: requirements.txt
	python3 -m venv .venv
	.venv/bin/python -m pip install -q -r requirements.txt
	touch $@

# Copy dist/ wherever the book is published from: make install DEST=dir
install: all
	@test -n "$(DEST)" || { echo "usage: make install DEST=<directory>"; exit 1; }
	mkdir -p $(DEST)
	rsync -a --delete dist/ $(DEST)/

clean:
	rm -rf build dist

.PHONY: all web pdf venv install clean

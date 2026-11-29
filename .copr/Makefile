# COPR (metoda make_srpm) uruchamia: make -f .copr/Makefile srpm outdir=KATALOG spec=PLIK.spec
# jako root w chroocie mock, w katalogu repo sklonowanego na commicie z tagu. Pakiet powstaje tylko
# z commitu z tagiem vVERSION, żeby ręczna budowa z main nie wydała kodu pod numerem starej wersji.
srpm:
	dnf -y install git-core rpm-build
	set -eu; \
	wersja=$$(rpmspec -q --srpm --qf "%{version}" "$(spec)"); \
	git -c safe.directory="*" tag --points-at HEAD | grep -qx "v$$wersja" || \
		{ echo "HEAD has no tag v$$wersja, COPR builds only tagged releases" >&2; exit 1; }; \
	zrodla=$$(mktemp -d); \
	git -c safe.directory="*" archive --prefix="cyrber-sweep-$$wersja/" -o "$$zrodla/cyrber-sweep-$$wersja.tar.gz" HEAD; \
	rpmbuild -bs --define "_sourcedir $$zrodla" --define "_srcrpmdir $(outdir)" "$(spec)"

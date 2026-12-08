PY?=python
PELICAN?=pelican
PELICANOPTS=

BASEDIR=$(CURDIR)
INPUTDIR=$(BASEDIR)/content
OUTPUTDIR=$(BASEDIR)/output
CONFFILE=$(BASEDIR)/pelicanconf.py
PUBLISHCONF=$(BASEDIR)/publishconf.py

# Quartz + public vault (recommended)
VAULT_DIR?=$(BASEDIR)/vault
QUARTZ_DIR?=$(BASEDIR)/quartz
QUARTZ_SITE_CONTENT_DIR?=$(BASEDIR)/site-content
QUARTZ_UPSTREAM?=https://github.com/jackyzha0/quartz.git
QUARTZ_REF?=v4
SITE_DOMAIN?=burton-krahn.com

FTP_HOST=localhost
FTP_USER=anonymous
FTP_TARGET_DIR=/

SSH_HOST=localhost
SSH_PORT=22
SSH_USER=root
SSH_TARGET_DIR=/var/www

S3_BUCKET=my_s3_bucket

CLOUDFILES_USERNAME=my_rackspace_username
CLOUDFILES_API_KEY=my_rackspace_api_key
CLOUDFILES_CONTAINER=my_cloudfiles_container

DROPBOX_DIR=~/Dropbox/Public/

GITHUB_PAGES_BRANCH=gh-pages

DEBUG ?= 0
ifeq ($(DEBUG), 1)
	PELICANOPTS += -D
endif

RELATIVE ?= 0
ifeq ($(RELATIVE), 1)
	PELICANOPTS += --relative-urls
endif

help:
	@echo 'Makefile for a pelican Web site                                           '
	@echo '                                                                          '
	@echo 'Usage:                                                                    '
	@echo '   make html                           (re)generate the web site          '
	@echo '   make clean                          remove the generated files         '
	@echo '   make regenerate                     regenerate files upon modification '
	@echo '   make publish                        generate using production settings '
	@echo '   make serve [PORT=8000]              serve site at http://localhost:8000'
	@echo '   make serve-global [SERVER=0.0.0.0]  serve (as root) to $(SERVER):80    '
	@echo '   make devserver [PORT=8000]          start/restart develop_server.sh    '
	@echo '   make stopserver                     stop local server                  '
	@echo '   make ssh_upload                     upload the web site via SSH        '
	@echo '   make rsync_upload                   upload the web site via rsync+ssh  '
	@echo '   make dropbox_upload                 upload the web site via Dropbox    '
	@echo '   make ftp_upload                     upload the web site via FTP        '
	@echo '   make s3_upload                      upload the web site via S3         '
	@echo '   make cf_upload                      upload the web site via Cloud Files'
	@echo '   make github                         upload the web site via gh-pages   '
	@echo '                                                                          '
	@echo 'Set the DEBUG variable to 1 to enable debugging, e.g. make DEBUG=1 html   '
	@echo 'Set the RELATIVE variable to 1 to enable relative urls                    '
	@echo '                                                                          '

html:
	$(PELICAN) $(INPUTDIR) -o $(OUTPUTDIR) -s $(CONFFILE) $(PELICANOPTS)

clean:
	[ ! -d $(OUTPUTDIR) ] || rm -rf $(OUTPUTDIR)

regenerate:
	$(PELICAN) -r $(INPUTDIR) -o $(OUTPUTDIR) -s $(CONFFILE) $(PELICANOPTS)

serve:
ifdef PORT
	cd $(OUTPUTDIR) && $(PY) -m pelican.server $(PORT)
else
	cd $(OUTPUTDIR) && $(PY) -m pelican.server
endif

serve-global:
ifdef SERVER
	cd $(OUTPUTDIR) && $(PY) -m pelican.server 80 $(SERVER)
else
	cd $(OUTPUTDIR) && $(PY) -m pelican.server 80 0.0.0.0
endif


devserver:
ifdef PORT
	$(BASEDIR)/develop_server.sh restart $(PORT)
else
	$(BASEDIR)/develop_server.sh restart
endif

stopserver:
	$(BASEDIR)/develop_server.sh stop
	@echo 'Stopped Pelican and SimpleHTTPServer processes running in background.'

# Legacy Pelican publishing (kept for reference)
pelican-publish:
	$(PELICAN) $(INPUTDIR) -o $(OUTPUTDIR) -s $(PUBLISHCONF) $(PELICANOPTS)

# Publish the Quartz site (GitHub Pages + CNAME=burton-krahn.com)
publish: quartz-publish

ssh_upload: publish
	scp -P $(SSH_PORT) -r $(OUTPUTDIR)/* $(SSH_USER)@$(SSH_HOST):$(SSH_TARGET_DIR)

rsync_upload: publish
	rsync -e "ssh -p $(SSH_PORT)" -P -rvzc --delete $(OUTPUTDIR)/ $(SSH_USER)@$(SSH_HOST):$(SSH_TARGET_DIR) --cvs-exclude

dropbox_upload: publish
	cp -r $(OUTPUTDIR)/* $(DROPBOX_DIR)

ftp_upload: publish
	lftp ftp://$(FTP_USER)@$(FTP_HOST) -e "mirror -R $(OUTPUTDIR) $(FTP_TARGET_DIR) ; quit"

s3_upload: publish
	s3cmd sync $(OUTPUTDIR)/ s3://$(S3_BUCKET) --acl-public --delete-removed --guess-mime-type

cf_upload: publish
	cd $(OUTPUTDIR) && swift -v -A https://auth.api.rackspacecloud.com/v1.0 -U $(CLOUDFILES_USERNAME) -K $(CLOUDFILES_API_KEY) upload -c $(CLOUDFILES_CONTAINER) .

github: publish
	ghp-import -m "Generate Pelican site" -b $(GITHUB_PAGES_BRANCH) $(OUTPUTDIR)
	git push -f git@github.com:noelbk/noelbk.github.io.git $(GITHUB_PAGES_BRANCH):master

# New local preview flow (Quartz)
.PHONY: build preview sync-vault quartz-publish preview-stop quartz-update check-pushed

PREVIEW_HOST?=127.0.0.1
PREVIEW_PORT?=4321
VAULT_WATCH_PID_FILE?=$(BASEDIR)/.vault-watch.pid

preview-stop:
	@pids="$$(lsof -ti tcp:$(PREVIEW_PORT) 2>/dev/null)"; \
	if [ -n "$$pids" ]; then \
	  echo "Stopping preview on port $(PREVIEW_PORT): $$pids"; \
	  kill $$pids || true; \
	fi; \
	if [ -f "$(VAULT_WATCH_PID_FILE)" ]; then \
	  watcher_pid="$$(cat "$(VAULT_WATCH_PID_FILE)" 2>/dev/null)"; \
	  if [ -n "$$watcher_pid" ] && kill -0 "$$watcher_pid" 2>/dev/null; then \
	    echo "Stopping vault watcher: $$watcher_pid"; \
	    kill "$$watcher_pid" || true; \
	  fi; \
	  rm -f "$(VAULT_WATCH_PID_FILE)"; \
	fi

sync-vault:
	VAULT_DIR=$(VAULT_DIR) QUARTZ_DIR=$(QUARTZ_DIR) QUARTZ_CONTENT_DIR=$(QUARTZ_SITE_CONTENT_DIR) node $(BASEDIR)/tools/sync-vault-to-quartz.mjs

build: preview-stop sync-vault
	npm --prefix $(QUARTZ_DIR) install
	cd $(QUARTZ_DIR) && npx quartz build -d ../site-content

preview: preview-stop sync-vault
	npm --prefix $(QUARTZ_DIR) install
	@set -e; \
	VAULT_DIR="$(VAULT_DIR)" QUARTZ_DIR="$(QUARTZ_DIR)" QUARTZ_CONTENT_DIR="$(QUARTZ_SITE_CONTENT_DIR)" node "$(BASEDIR)/tools/watch-vault-to-quartz.mjs" & \
	watcher_pid="$$!"; \
	echo "$$watcher_pid" > "$(VAULT_WATCH_PID_FILE)"; \
	trap 'kill "$$watcher_pid" 2>/dev/null || true; rm -f "$(VAULT_WATCH_PID_FILE)"' EXIT INT TERM; \
	cd "$(QUARTZ_DIR)" && npx quartz build -d ../site-content --serve --port $(PREVIEW_PORT)

# Publish only what is committed and pushed: the live site must always match GitHub.
quartz-publish: check-pushed
	$(MAKE) build
	cd $(QUARTZ_DIR) && npx gh-pages -d public -b gh-pages --nojekyll --cname $(SITE_DOMAIN)

check-pushed:
	@set -e; cd "$(BASEDIR)"; \
	if [ -n "$$(git status --porcelain)" ]; then \
	  git status --short; \
	  echo "publish: commit (or stash) the changes above and push first"; exit 1; \
	fi; \
	branch="$$(git rev-parse --abbrev-ref HEAD)"; \
	git fetch -q origin "$$branch"; \
	if [ "$$(git rev-parse HEAD)" != "$$(git rev-parse "origin/$$branch")" ]; then \
	  git status -sb | head -1; \
	  echo "publish: $$branch differs from origin/$$branch; push (or pull) first"; exit 1; \
	fi

# Update vendored Quartz from upstream v4.
# Replaces ./quartz entirely, then reapplies local tweaks (CNAME + deps).
quartz-update:
	@echo "Updating Quartz from $(QUARTZ_UPSTREAM) ($(QUARTZ_REF))"
	@rm -rf $(BASEDIR)/.quartz-tmp
	git clone --depth 1 --branch $(QUARTZ_REF) $(QUARTZ_UPSTREAM) $(BASEDIR)/.quartz-tmp
	@rm -rf $(BASEDIR)/.quartz-tmp/.git
	@rm -rf $(QUARTZ_DIR)
	@mv $(BASEDIR)/.quartz-tmp $(QUARTZ_DIR)
	@mkdir -p $(QUARTZ_DIR)/quartz/static
	@printf "%s\n" "$(SITE_DOMAIN)" > $(QUARTZ_DIR)/quartz/static/CNAME
	npm --prefix $(QUARTZ_DIR) install node-tikzjax @resvg/resvg-js

.PHONY: html help clean regenerate serve serve-global devserver publish pelican-publish ssh_upload rsync_upload dropbox_upload ftp_upload s3_upload cf_upload github

.PHONY: help bootstrap teardown validate pre-commit-install run-pre-commit krew-setup test-policies

help:
	@echo "Available commands:"
	@echo "  make bootstrap          - Bootstrap local Kind cluster, Kgateway, and Kyverno"
	@echo "  make teardown           - Delete the Kind cluster and clean up configurations"
	@echo "  make validate           - Run dry-run syntax checks on policies and manifests in cluster"
	@echo "  make pre-commit-install - Install pre-commit git hooks"
	@echo "  make run-pre-commit     - Manually run pre-commit hooks on all files"
	@echo "  make krew-setup         - Install required kubectl krew plugins (kyverno, neat)"
	@echo "  make test-policies      - Validate Kyverno policies offline using the kyverno CLI"

bootstrap:
	@chmod +x setup.sh
	@./setup.sh

teardown:
	@chmod +x cleanup.sh
	@./cleanup.sh

validate:
	@echo "Validating syntax of Kyverno policies..."
	@find policies/ -name "*.yaml" -exec kubectl apply --dry-run=client -f {} \;
	@echo "Validating syntax of Demo manifests..."
	@find demo/ -name "*.yaml" -exec kubectl apply --dry-run=client -f {} \;

pre-commit-install:
	@pre-commit install

run-pre-commit:
	@pre-commit run --all-files

krew-setup:
	@export PATH="$${KREW_ROOT:-$$HOME/.krew}/bin:$$PATH"; \
	if ! kubectl krew version >/dev/null 2>&1; then \
		echo "⏳ Installing Kubectl Krew plugin manager..."; \
		( \
			set -x; cd "$$(mktemp -d)" && \
			OS="$$(uname | tr '[:upper:]' '[:lower:]')" && \
			ARCH="$$(uname -m | sed -e 's/x86_64/amd64/' -e 's/\(arm\)\(64\)\?.*/\1\2/' -e 's/aarch64/arm64/')" && \
			KREW="krew-$${OS}_$${ARCH}" && \
			curl -fsSLO "https://github.com/kubernetes-sigs/krew/releases/latest/download/$${KREW}.tar.gz" && \
			tar -zxvf "$${KREW}.tar.gz" && \
			./"$${KREW}" install krew \
		); \
	fi; \
	echo "⏳ Configuring kubectl security scanners and plugins..."; \
	kubectl krew update; \
	for plugin in kyverno neat kubesec-scan popeye; do \
		echo "   - Installing $$plugin..."; \
		if ! log_output=$$(kubectl krew install "$$plugin" 2>&1); then \
			echo "$$log_output" | grep -v -E "(WARNING: You installed plugin|not audited for security|Run them at your own risk)" || true; \
			echo "⚠️ Warning: Failed to install $$plugin."; \
		else \
			echo "$$log_output" | grep -v -E "(WARNING: You installed plugin|not audited for security|Run them at your own risk)" || true; \
		fi; \
	done


test-policies:
	@echo "Validating Kyverno policy schemas and dry-running against demo manifests..."
	@export PATH="$${KREW_ROOT:-$$HOME/.krew}/bin:$$PATH"; \
	if command -v kyverno >/dev/null 2>&1; then \
		kyverno apply policies/ --resource demo/gateway-insecure.yaml --resource demo/gateway-secure.yaml --resource demo/route-normal.yaml --resource demo/route-hijacker.yaml --resource demo/route-no-timeout.yaml; \
	elif kubectl kyverno >/dev/null 2>&1; then \
		kubectl kyverno apply policies/ --resource demo/gateway-insecure.yaml --resource demo/gateway-secure.yaml --resource demo/route-normal.yaml --resource demo/route-hijacker.yaml --resource demo/route-no-timeout.yaml; \
	else \
		echo "Kyverno CLI is not installed. Run 'make krew-setup' or install it from https://kyverno.io/docs/kyverno-cli/"; \
		exit 1; \
	fi

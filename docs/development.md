# Guia de Desenvolvimento — `blood_proxy`

## Pré-requisitos

### Ciclo rápido (sem LLVM)
- **[Blood](https://github.com/anomalyco/blood)** `0.0.28+` (`blood check`, `blood test --engine vm`, `blood lint`)
- PowerShell 7 (`pwsh`) para validação dos scripts e uso do `orchestrator.ps1`

### Build nativo `.exe` no Windows
- **LLVM / Clang 16+** (`clang.exe`, `lld-link.exe`)
- **MSVC CRT + Windows SDK (`x86_64`)** (via Visual Studio Build Tools ou `xwin`)
- Configure no ambiente caso não estejam nos caminhos padrão:
  - `BLOOD_CC` (caminho para `clang.exe`)
  - `LIB` (diretórios contendo `msvcrt.lib`, `ucrt.lib`, `kernel32.lib`, `ws2_32.lib`)
  - `INCLUDE` (diretórios de headers CRT/Windows SDK)

### Inspeção HTTPS (opcional)
- `pip install mitmproxy`
- Detecção automática de `mitmweb.exe` em:
  1. `MITMWEB_PATH`
  2. `%LOCALAPPDATA%\blood-proxy\mitmproxy-venv\Scripts\mitmweb.exe`
  3. `PATH` (`where.exe mitmweb.exe`)

## Orquestrador

Use o script [orchestrator.ps1](../orchestrator.ps1) para executar todas as verificações de forma padronizada:

```powershell
# Pipeline rápido: audit -> scripts -> check -> test -> lint -> build -> smoke
.\orchestrator.ps1

# Pipeline completo: inclui PSScriptAnalyzer, testes de integração e pacote ZIP
.\orchestrator.ps1 -Stage full

# Etapas individuais
.\orchestrator.ps1 -Stage status
.\orchestrator.ps1 -Stage audit
.\orchestrator.ps1 -Stage scripts
.\orchestrator.ps1 -Stage analyze
.\orchestrator.ps1 -Stage check
.\orchestrator.ps1 -Stage test
.\orchestrator.ps1 -Stage lint
.\orchestrator.ps1 -Stage build
.\orchestrator.ps1 -Stage smoke
.\orchestrator.ps1 -Stage integration
.\orchestrator.ps1 -Stage package
```

## Convenções de código Blood

- Comentários com `//` ou `///` (sem `/* */`).
- Mantenha funções de parsing, filtros e formatação **puras** (sem `needs`), com testes unitários no próprio arquivo `.blood`.
- Nunca adicione caminhos pessoais, tokens, domínios privados ou certificados ao repositório.
- Evite `catch { _ => ... }` silenciosos; capture variantes explícitas ou registre/propague o erro.
- Antes de abrir PR ou dar `push`, execute `.\orchestrator.ps1 -Stage pipeline`.

## Como adicionar uma nova funcionalidade

1. **Atualize a especificação** em `specs/SPEC.md` (contrato CLI, rota HTTP ou schema JSON).
2. **Implemente o núcleo puro** (ex.: em `http_msg.blood`, `history.blood` ou novo módulo) com `test "..." { ... }`.
3. **Conecte o efeito/rota** em `proxy.blood`, `portal.blood` ou `main.blood`.
4. **Atualize documentação** (`README.md` / `docs/architecture.md`) se mudar contratos públicos.
5. **Valide** com `.\orchestrator.ps1 -Stage pipeline` e garanta `0` erros e `0` lint findings.

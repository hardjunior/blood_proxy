# Roadmap de Evolução — `blood_proxy`

## Fase 1 — MVP Funcional (concluída)
- [x] Proxy HTTP/1.1 clean-room em Blood (`std.sys.Net` / `std.sys.Dns`)
- [x] Portal web guiado em `127.0.0.1:8080` com auto-abertura e `/api/status`
- [x] Filtros combinados (`host`, `method`, `status`, `q`) + gerador de expressão `mitmweb`
- [x] Histórico em memória (`/history` e `/history.json`)
- [x] `repeater`, `inspect` e `decode` via CLI (e `decoder` no portal)
- [x] Launcher de aplicativos `.exe` e Chrome isolado via scripts PowerShell
- [x] Orquestrador de qualidade (`orchestrator.ps1`), documentação (`docs/`) e especificação (`specs/`)

## Fase 2 — Robustez HTTP/1.1 & Concorrência (concluída)
- [x] Decodificação completa de respostas `Transfer-Encoding: chunked`
- [x] Suporte a payloads binários (não-UTF-8) usando `Bytes` em vez de `str`
- [x] Atendimento concorrente de múltiplos clientes (`std.tasks` / structured concurrency)
- [x] Timeout configurável para conexões upstream lentas

## Fase 3 — Produtividade & Persistência (concluída)
- [x] Coleções salvas do `repeater` em disco (JSON)
- [x] Botão "Enviar para Repeater" e "Reenviar" direto no portal web
- [x] Persistência opcional do histórico em JSONL (`--history-file`)
- [x] Diff visual entre duas respostas capturadas (*Comparer*)
- [x] Exportação de requisição em formato `curl`

## Fase 4 — Automação, CI e Distribuição (concluída)
- [x] Workflow de GitHub Actions executando `blood check`, `blood test --engine vm` e `blood lint`
- [x] Auditoria automatizada de scripts PowerShell (PSScriptAnalyzer)
- [x] Empacotamento de release Windows (`blood_proxy.exe` + scripts + `README.md`)
- [x] Testes de integração ponta a ponta com servidor HTTP mock determinístico

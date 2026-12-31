# blood_proxy Companion (Extensão Opcional — Manifest V3)

Extensão leve para Chrome/Edge que integra o navegador ao portal local `blood_proxy` com permissões mínimas (`activeTab`, `tabs`, `clipboardWrite` e acesso apenas a `http://127.0.0.1/*`).

## O que ela faz
- Mostra status ao vivo do `blood_proxy` (`online`/`offline`, capturas, workers e confiança do certificado CA).
- Detecta o domínio da aba ativa para:
  - abrir o portal já filtrado naquele domínio (`#traffic?host=...`);
  - copiar o filtro exato para o `mitmweb` (`~d <dominio>`);
  - enviar manualmente a URL da aba ativa para o histórico via `POST /api/ingest` (sem rastreamento em background).
- Inclui um **Decoder rápido** (Base64 / Hex / URL).

## Como carregar no Chrome / Edge
1. Abra `chrome://extensions` (ou `edge://extensions`).
2. Ative o **Modo do desenvolvedor**.
3. Clique em **Carregar sem compactação** (*Load unpacked*).
4. Selecione esta pasta: `extension/`.

> **Privacidade:** a extensão não altera tráfego em segundo plano, não lê cookies e só se comunica com `http://127.0.0.1` quando você abre o popup ou clica em uma ação.

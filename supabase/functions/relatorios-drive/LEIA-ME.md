# Relatórios do cliente pelo Google Drive (v98)

Alguns clientes mandam relatórios do serviço por uma pasta compartilhada do Google Drive.
O primeiro é o **SESC FAZENDINHA (C071)**: a pasta é compartilhada com
`fazendinha.grupobvek@gmail.com` e os relatórios vão para o contrato **C071-0016**
(Verde Brasilis › 20.2_PROJETOS › C071-0016 SESC FAZENDINHA HORTAS › RELATORIOS DO CLIENTE).

```
Cliente sobe o arquivo na pasta do Drive
        │  (a cada 15 min)
Script do Google (Apps Script) na conta Gmail que recebe a pasta
        │  arquivo + código secreto
Função "relatorios-drive" (Supabase)
        ├── copia para a pasta do contrato no SharePoint (subpasta criada sozinha)
        ├── grava em relatorios_cliente (um registro por arquivo — nunca duplica)
        └── aviso no celular/computador dos administradores
CRM: faixa "Relatórios novos dos clientes" no topo + ficha do cliente → Relatórios do cliente
```

## Como ligar (uma vez só)

1. **Banco**: rode `supabase/migracao_crm_v98_relatorios_cliente_drive.sql` no SQL Editor.
2. **Função**: Supabase → Edge Functions → *Deploy new function* com o nome
   `relatorios-drive` e o conteúdo de `index.ts` (ou `supabase functions deploy relatorios-drive`).
   Publicação normal (não precisa desligar a verificação de JWT). Os segredos do Microsoft 365
   (`MS_TENANT_ID`, `MS_CLIENT_ID`, `MS_CLIENT_SECRET`) já existem — são os da função `sharepoint`.
3. **CRM**: Clientes → C071 → *Relatórios do cliente* → **Configurar recebimento**:
   confira o contrato, cole o link da pasta do Drive, salve, clique em *Conferir pasta no SharePoint*
   e depois em **Copiar script**.
4. **Google**: entre em script.google.com **com a conta que recebe a pasta**, *Novo projeto*,
   cole o script, salve, escolha a função `instalar` e clique em *Executar*. Autorize
   (*Avançado → Acessar … (não seguro)* — o aviso é porque o script é nosso, não da loja do Google).

## Detalhes

- O nome no SharePoint ganha a data de envio na frente (`2026-12-05_Relatorio semanal.pdf`):
  fica em ordem e relatórios com o mesmo nome não se sobrescrevem.
- Documento/Planilha/Apresentação do Google vira PDF. Subpastas do Drive são lidas (até 3 níveis).
- Arquivo apagado ou alterado no Drive depois de copiado **não** muda nada no CRM nem no SharePoint.
- Limite de 50 MB por arquivo.
- Se o script parar (senha da conta trocada, autorização retirada), a ficha do cliente mostra
  "último contato há …" em vermelho depois de 3 horas.
- Novo cliente com o mesmo esquema: crie a conta Gmail, peça ao cliente para compartilhar a pasta
  com ela e repita os passos 3 e 4 na ficha desse cliente.

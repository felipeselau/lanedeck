# Lançar pelo GitHub, sem conta paga da Apple

Um push de tag `v0.1.0` testa, assina, monta o `.dmg` e cria um rascunho de release. Você confere e publica o rascunho no GitHub.

## Uma vez só

O repositório precisa de dois segredos do GitHub Actions: `SIGNING_CERTIFICATE`, o certificado `.p12` em base64, e `SIGNING_PASSWORD`, a senha dele. Guarde uma cópia segura fora do repositório.

O certificado é autoassinado. Ele não tira o aviso do macOS, mas mantém a mesma identidade em todas as versões, para o macOS não pedir de novo as permissões de pastas a cada atualização.

## A cada versão

1. Mude `CFBundleShortVersionString` e `CFBundleVersion` em `Resources/Info.plist`.
2. Escreva `docs/notes/vX.Y.Z.md`. O texto de `docs/INSTALL.md` entra logo depois.
3. Faça commit, espere os testes passarem, crie a tag com o mesmo número e envie.
4. Baixe o `.dmg` do rascunho, confira o sha256 e a assinatura, e publique.

O `.dmg` é só para Apple Silicon e não é notarizado.

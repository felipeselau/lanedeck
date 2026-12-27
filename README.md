# Criativos do Lanedeck

Vídeos e imagens do Lanedeck feitos e julgados por agentes. O resultado aprovado fica em `delivered/`. Nada é publicado daqui, e esta branch nunca entra na `main`.

## Usar

1. Escreva em `capture-ref` a tag ou branch do app e faça push. O workflow Captures desenha as telas com dados de exemplo em um Mac do GitHub.
2. O workflow deixa as telas na branch `creative-captures`, que ele substitui a cada vez. Baixe a pasta `pictures` dela e rode `scripts/fetch-captures.sh <pasta>`.
3. Abra `claude` nesta pasta e rode `/creative-run readme-hero pt`.

Formatos: `readme-hero` (vídeo de 18 a 30 s), `feature-clip` (5 a 12 s) e `social-preview` (capa de 1280 × 640). Idiomas: `en` e `pt`.

## Como funciona

1. O diretor escreve duas histórias. Um script confere duração, tempo de leitura, frase principal, palavras proibidas e se cada afirmação tem uma tela real.
2. Dois montadores constroem os filmes no HyperFrames, passando de um estado real do painel para o próximo.
3. Um portão automático confere texto, origem das imagens, formato, tela vazia, imagem parada e flashes.
4. Três juízes independentes olham os quadros: verdade, acabamento e um espectador que nunca viu o app.
5. Só o que foi reprovado é corrigido, em até três rodadas. Se nenhum filme passar, nada é entregue.
6. O desempate é às cegas, com a ordem trocada.
7. Antes da entrega, o júri precisa achar quatro defeitos plantados. Mudar regra, agente ou fato exige calibrar de novo.

O que pode ser dito está em `product/facts.json`, e o que não pode, em `limits` no mesmo arquivo.

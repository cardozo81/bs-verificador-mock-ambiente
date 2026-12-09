'use strict';
window.BC_CATALOGO = [
  {
    "id": "inicio",
    "tipo": "inicio",
    "titulo": "Início",
    "categoria": "Central",
    "pagina": "index.html",
    "descricao": "Ponto de entrada."
  },
  {
    "id": "utilizacao-mocks",
    "tipo": "manual",
    "titulo": "Utilização de mocks",
    "categoria": "Manuais",
    "pagina": "manuais/utilizacao-mocks/index.html",
    "descricao": "Padrão de configuração, ativação, desativação e validação.",
    "relacoes": [
      "auditoria-mocks"
    ]
  },
  {
    "id": "auditoria-mocks",
    "tipo": "ferramenta",
    "titulo": "Auditoria de Mocks",
    "categoria": "Ferramentas",
    "pagina": "ferramentas/verificador-mock/index.html",
    "descricao": "Auditoria estática da utilização de mocks em Definitions.",
    "relacoes": [
      "utilizacao-mocks",
      "ambientes"
    ]
  },
  {
    "id": "ambientes",
    "tipo": "configuracao",
    "titulo": "Ambientes e diretórios",
    "categoria": "Configurações",
    "pagina": "configuracoes/index.html",
    "descricao": "Inventário local de ambientes e diretórios externos."
  },
  {
    "id": "glossario",
    "tipo": "referencia",
    "titulo": "Glossário",
    "categoria": "Referências",
    "pagina": "glossario/index.html",
    "descricao": "Termos e classificações técnicas."
  }
];

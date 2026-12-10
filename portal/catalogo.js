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
    "id": "instalacao",
    "tipo": "orientacao",
    "titulo": "Instalação e atualização",
    "categoria": "Central",
    "pagina": "instalacao/index.html",
    "descricao": "Instalação local, atualização segura e configuração inicial."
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
    "id": "configuracao-endpoints-mock",
    "tipo": "manual",
    "titulo": "Configuração de endpoints de mock",
    "categoria": "Manuais",
    "pagina": "manuais/configuracao-endpoints-mock/index.html",
    "descricao": "Padrão de nomenclatura, escopo de APIs e configuração de RESTEndpoints.",
    "relacoes": [
      "auditoria-mocks",
      "utilizacao-mocks"
    ]
  },
  {
    "id": "auditoria-mocks",
    "tipo": "ferramenta",
    "titulo": "Auditoria de Mocks",
    "categoria": "Ferramentas",
    "pagina": "ferramentas/verificador-mock/index.html",
    "descricao": "Auditoria estática de utilização e configuração dos endpoints de mock em Definitions.",
    "relacoes": [
      "utilizacao-mocks",
      "ambientes",
      "configuracao-endpoints-mock"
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

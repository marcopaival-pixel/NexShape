# Credenciais e acessos — homologação compartilhada

Documentação operacional (sem segredos no Git).

## Rotação obrigatória

| Item | Ação |
|------|------|
| `MASTER_USER_PASSWORD` | Rotacionar se alguma vez exposta em log/chat; atualizar só no `docker/.env.staging` (mode 600) |
| BasicAuth Traefik | Uma conta **por testador** em `/data/coolify/proxy/auth/nexshape-staging.htpasswd` |
| Contas NexShape | Utilizadores individuais (não partilhar admin master) |
| Sanctum mobile | Tokens por dispositivo/testador |

## BasicAuth vs SSH

- Credenciais **htpasswd** são independentes do utilizador Linux/SSH da VPS.
- Proibido partilhar o utilizador **master** da aplicação para testes externos.
- Revogar entradas htpasswd e desativar utilizadores NexShape ao término da homologação.

## API mobile (acesso privado inicial)

| Canal | Auth | Uso |
|-------|------|-----|
| HTTPS público | BasicAuth + Bearer **incompatíveis** | Browser homolog |
| `127.0.0.1:18081` via túnel | Só Bearer Sanctum | C3 mobile — usar utilizador Linux **dedicado** com `ForceCommand`/`AllowTcpForwarding` apenas para portas 18081/18082, **sem** shell administrativo |
| VPN (futuro) | Política própria | Fora do escopo atual |

### Exemplo política SSH (VPS — revisão manual)

Utilizador `homolog-mobile` sem password, chave SSH individual, em `authorized_keys`:

```
restrict,port-forwarding,command="/bin/false" ssh-ed25519 AAAA... tester@device
```

Estação:

```bash
ssh -N -L 18081:127.0.0.1:18081 homolog-mobile@vps
```

App aponta para `http://127.0.0.1:18081` — **não** reutiliza credenciais BasicAuth nem conta root.

## Registo de testadores

Manter folha operacional fora do Git (ex.: `/root/nexshape-security/homolog-testers.csv`):

| Nome | BasicAuth user | NexShape user | SSH tunnel | Data revogação |
|------|----------------|---------------|------------|----------------|
| … | … | … | sim/não | … |
# Lab #8 — Infraestructura como Código con Terraform (Azure)

**Curso:** BluePrints / ARSW  
**Duración estimada:** 2–3 horas (base) + 1–2 horas (retos)  
**Última actualización:** 2025-11-09

## Propósito

Modernizar el laboratorio de balanceo de carga en Azure usando **Terraform** para definir, aprovisionar y versionar la infraestructura. El objetivo es que los estudiantes diseñen y desplieguen una arquitectura reproducible, segura y con buenas prácticas de _IaC_.

## Objetivos de aprendizaje

1. Modelar infraestructura de Azure con Terraform (providers, state, módulos y variables).
2. Desplegar una arquitectura de **alta disponibilidad** con **Load Balancer** (L4) y 2+ VMs Linux.
3. Endurecer mínimamente la seguridad: **NSG**, **SSH por clave**, **tags**, _naming conventions_.
4. Integrar **backend remoto** para el _state_ en Azure Storage con _state locking_.
5. Automatizar _plan_/**apply** desde **GitHub Actions** con autenticación OIDC (sin secretos largos).
6. Validar operación (health probe, página de prueba), observar costos y destruir con seguridad.

> **Nota:** Este lab reemplaza la versión clásica basada en acciones manuales. Enfócate en _IaC_ y _pipelines_.

---

## Arquitectura objetivo

- **Resource Group** (p. ej. `rg-lab8-<alias>`)
- **Virtual Network** con 2 subredes:
  - `subnet-web`: VMs detrás de **Azure Load Balancer (público)**
  - `subnet-mgmt`: Bastion o salto (opcional)
- **Network Security Group**: solo permite **80/TCP** (HTTP) desde Internet al LB y **22/TCP** (SSH) solo desde tu IP pública.
- **Load Balancer** público:
  - Frontend IP pública
  - Backend pool con 2+ VMs
  - **Health probe** (TCP/80 o HTTP)
  - **Load balancing rule** (80 → 80)
- **2+ VMs Linux** (Ubuntu LTS) con cloud-init/Custom Script Extension para instalar **nginx** y servir una página con el **hostname**.
- **Azure Storage Account + Container** para Terraform **remote state** (con bloqueo).
- **Etiquetas (tags)**: `owner`, `course`, `env`, `expires`.

> **Opcional** (retos): usar **VM Scale Set**, o reemplazar LB por **Application Gateway** (L7).

---

## Requisitos previos

- Cuenta/Subscription en Azure (Azure for Students o equivalente).
- **Azure CLI** (`az`) y **Terraform >= 1.6** instalados en tu equipo.
- **SSH key** generada (ej. `ssh-keygen -t ed25519`).
- Cuenta en **GitHub** para ejecutar el pipeline de Actions.

---

## Estructura del repositorio (sugerida)

```
.
├─ infra/
│  ├─ main.tf
│  ├─ providers.tf
│  ├─ variables.tf
│  ├─ outputs.tf
│  ├─ backend.hcl.example
│  ├─ cloud-init.yaml
│  └─ env/
│     ├─ dev.tfvars
│     └─ prod.tfvars (opcional)
├─ modules/
│  ├─ vnet/
│  │  ├─ main.tf
│  │  ├─ variables.tf
│  │  └─ outputs.tf
│  ├─ compute/
│  │  ├─ main.tf
│  │  ├─ variables.tf
│  │  └─ outputs.tf
│  └─ lb/
│     ├─ main.tf
│     ├─ variables.tf
│     └─ outputs.tf
└─ .github/workflows/terraform.yml
```

---

## Bootstrap del backend remoto

Primero crea el **Resource Group**, **Storage Account** y **Container** para el _state_:

```bash
# Nombres únicos
SUFFIX=$RANDOM
LOCATION=eastus
RG=rg-tfstate-lab8
STO=sttfstate${SUFFIX}
CONTAINER=tfstate

az group create -n $RG -l $LOCATION
az storage account create -g $RG -n $STO -l $LOCATION --sku Standard_LRS --encryption-services blob
az storage container create --name $CONTAINER --account-name $STO
```

Completa `infra/backend.hcl.example` con los valores creados y renómbralo a `backend.hcl`.

---

## Variables principales (ejemplo)

En `infra/variables.tf` define:

- `prefix`, `location`, `vm_count`, `admin_username`, `ssh_public_key`
- `allow_ssh_from_cidr` (tu IPv4 en /32)
- `tags` (map)

En `infra/env/dev.tfvars`:

```hcl
prefix        = "lab8"
location      = "eastus"
vm_count      = 2
admin_username= "student"
ssh_public_key= "~/.ssh/id_ed25519.pub"
allow_ssh_from_cidr = "X.X.X.X/32" # TU IP
tags = { owner = "tu-alias", course = "ARSW/BluePrints", env = "dev", expires = "2025-12-31" }
```

---

## cloud-init de las VMs

Archivo `infra/cloud-init.yaml` (instala nginx y muestra el hostname):

```yaml
#cloud-config
package_update: true
packages:
  - nginx
runcmd:
  - echo "Hola desde $(hostname)" > /var/www/html/index.nginx-debian.html
  - systemctl enable nginx
  - systemctl restart nginx
```

---

## Flujo de trabajo local

```bash
cd infra

# Autenticación en Azure
az login
az account show # verifica la suscripción activa

# Inicializa Terraform con backend remoto
terraform init -backend-config=backend.hcl

# Revisión rápida
terraform fmt -recursive
terraform validate

# Plan con variables de dev
terraform plan -var-file=env/dev.tfvars -out plan.tfplan

# Apply
terraform apply "plan.tfplan"

# Verifica el LB público (cambia por tu IP)
curl http://$(terraform output -raw lb_public_ip)
```

**Outputs esperados** (ejemplo):

- `lb_public_ip`
- `resource_group_name`
- `vm_names`

---

## GitHub Actions (CI/CD con OIDC)

El _workflow_ `.github/workflows/terraform.yml`:

- Ejecuta `fmt`, `validate` y `plan` en cada PR.
- Publica el plan como artefacto/comentario.
- Job manual `apply` con _workflow_dispatch_ y aprobación.

**Configura OIDC** en Azure (federación con tu repositorio) y asigna el rol **Contributor** al _principal_ del _workflow_ sobre el RG del lab.

---

## Entregables en TEAMS

1. **Repositorio GitHub** del equipo con:
   - Código Terraform (módulos) y `cloud-init.yaml`.
   - `backend.hcl` **(sin secretos)** y `env/dev.tfvars` (sin llaves privadas).
   - Workflow de GitHub Actions y evidencias del `plan`.
2. **Diagrama** (componente y secuencia) del caso de estudio propuesto.
3. **URL/IP pública** del Load Balancer + **captura** mostrando respuesta de **2 VMs** (p. ej. refrescar y ver hostnames cambiar).
4. **Reflexión técnica** (1 página máx.): decisiones, trade‑offs, costos aproximados y cómo destruir seguro.
5. **Limpieza**: confirmar `terraform destroy` al finalizar.

---

## Rúbrica (100 pts)

- **Infra desplegada y funcional (40 pts):** LB, 2+ VMs, health probe, NSG correcto.
- **Buenas prácticas Terraform (20 pts):** módulos, variables, `fmt/validate`, _remote state_.
- **Seguridad y costos (15 pts):** SSH por clave, NSG mínimo, tags y _naming_; estimación de costos.
- **CI/CD (15 pts):** pipeline con `plan` automático y `apply` manual (OIDC).
- **Documentación y diagramas (10 pts):** README del equipo, diagramas claros y reflexión.

---

## Retos (elige 2+)

- Migrar a **VM Scale Set** con _Custom Script Extension_ o **cloud-init**.
- Reemplazar LB por **Application Gateway** con _probe_ HTTP y _path-based routing_ (si exponen múltiples apps).
- **Azure Bastion** para acceso SSH sin IP pública en VMs.
- **Alertas** de Azure Monitor (p. ej. estado del probe) y **Budget alert**.
- **Módulos privados** versionados con _semantic versioning_.

---

## Limpieza

```bash
terraform destroy -var-file=env/dev.tfvars
```

> **Tip:** Mantén los recursos etiquetados con `expires` y **elimina** todo al terminar.

---

## Desarrollo

### Requisitos previos

**Se descargan los requisitos previos**

1. Azure CLI
   [https://learn.microsoft.com/es-es/cli/azure/install-azure-cli?view=azure-cli-latest](Documentacón)
   Se usa el gestor de paquetes de windows para realizar la instalación, con el siguiente comando:

```bash
  winget install --exact --id Microsoft.AzureCLI
```

Para poder empezar a ejecutar comando, es necesario realizar el login, para lo que se usa el siguiente comando:

```bash
  az login
  az account show
```

El segundo comando para comprobar la suscripcion de ola cuenta.

2. Terraform
   [https://developer.hashicorp.com/terraform/install](Documentacón)
   Se instala la opción para windows y despues se actualiza la variable de entorno del sistema, por ultimo para validar la instalación se usa el comando :

```bash
  terraform -version
```

3. SSH key
   Generamos la ssh key con el siguiente comando:

```bash
  ssh-keygen -t ed25519
```

### Bootstrap del backend remoto

Se corren los siguientes comando primero exportando, los valores iniciales y despues corriendo los comandos para crear el grupo de recursos, storage account y storage container.

```bash
  # Nombres únicos
  SUFFIX=$RANDOM
  LOCATION=eastus
  RG=rg-tfstate-lab8
  STO=sttfstate${SUFFIX}
  CONTAINER=tfstate

  az group create -n $RG -l $LOCATION
  az storage account create -g $RG -n $STO -l $LOCATION --sku Standard_LRS --encryption-services blob
  az storage container create --name $CONTAINER --account-name $STO
```

Para crear el Resource Group, Storage Account y un Container dentro del storage. Tambien se llena el archivo backend.hcl.example con los valores creados y se renombra quitando el example. Dentro del portal de azure se valida la creacion de cada uno de los recursos.
![alt text](image-2.png)
![alt text](image-3.png)

Ahora se completa el archivo dev.tfvars, de la siguiente forma:

![alt text](image-1.png)

En este punto se prueba el flujo de trabajo local el cual es el siguiente:

```bash

  cd infra

  # Autenticación en Azure
  az login
  az account show # verifica la suscripción   activa

  # Inicializa Terraform con backend remoto
  terraform init -backend-config=backend.hcl

  # Revisión rápida
  terraform fmt -recursive
  terraform validate

  # Plan con variables de dev
  terraform plan -var-file=env/dev.tfvars -out  plan.tfplan

  # Apply
  terraform apply "plan.tfplan"

  # Verifica el LB público (cambia por tu IP)
  curl http://$(terraform output -raw   lb_public_ip)

```

### Se prueba el flujo:

```bash
  az login
  az account show
```
Este paso se salta por lo que ya se realizo el login.

```bash
  terraform init -backend-config=backend.hcl
```
Este comando hace tres cosas, descarga los providers, los modulos y conecta el backend, aparte guarda el estado en el azure storage.

```bash
  terraform fmt -recursive
  terraform validate
```
Con el primer comando, formatea todos los archivos tf, aplicando identación correcta, un ejemplo es el siguiente:

```hcl
  # Antes
  resource "azurerm_resource_group" "rg" {
  name="${var.prefix}-rg"
  location=var.location
  tags=var.tags
  }

  # Después de fmt
  resource "azurerm_resource_group" "rg" {
    name     = "${var.prefix}-rg"
    location = var.location
    tags     = var.tags
  }
```
Con el segundo comando se valida que sea logicamente correcto, al correrlo por primera vez, se encontraron varios errores, porque:

Faltaba el archivo de variables tf en el modulo compute, asi que se crea y tampoco tenia el output asi que se crea.

```bash
  terraform plan -var-file=env/dev.tfvars -out plan.tfplan
```
Compara el codigo actual con el estado actual, muestra lo que debe crear, modificar y destruir, solo es un calculo, con el primer atributo se guarda todo esto en un archivo y el segundo es el nombre del mismo.

```bash
  terraform apply "plan.tfplan"
```
Toma el plan que ya calculaste y lo ejecuta en Azure para crear la infraestructura, lee el plan y lo ejecuta en orden

![alt text](image-4.png)

```bash
  curl http://$(terraform output -raw lb_public_ip)
```

Se prueba el funcionamiento:
![alt text](image-5.png)
Al lanzar la peticion, se conecta al load balancer, que verifica y responde.

### GitHub Actions (CI/CD con OIDC)
Se siguio el flujo para construir terraformFinal.yml, pero no fue posible completar la utenticacion con azure por el client_id.

## Preguntas de reflexión

1. ¿Por qué L4 LB vs Application Gateway (L7) en tu caso? ¿Qué cambiaría?
- L4 (TCP) es la elección cuando necesitas pasar conexiones de bajo nivel como SSH o cualquier servicio que no sea HTTP. Funciona como “reenvío” directo: el tráfico TCP llega al backend sin       inspección.
- L7 (Application Gateway) es para HTTP/HTTPS: permite rutas por host/path, WAF, offloading TLS, etc., pero no puede hacer passthrough de SSH u otros protocolos TCP genéricos.
- Qué cambiaría si eligieras L7: deberías dejar de exponer SSH directamente y cambiar el acceso administrativo (por ejemplo, usar un bastion/VPN o túneles sobre HTTPS). Ganarías protección a       nivel aplicación (WAF, routing) pero perderías la posibilidad de enrutar SSH tal cual.
2. ¿Qué implicaciones de seguridad tiene exponer 22/TCP? ¿Cómo mitigarlas?
- Ataques de fuerza bruta y escaneo masivo.
- Posible explotación de vulnerabilidades en el servicio SSH.
- Punto de entrada para movimiento lateral en la red.
  
  Mitigaciones:
- Evitar exposición pública: usar Azure Bastion, un jumpbox en red privada o acceso por VPN corporativa.
- Restringir orígenes: solo permitir IPs o redes de administración en las reglas de firewall/NSG.
- Acceso por clave, no por contraseña: deshabilitar autenticación por contraseña y usar claves SSH.
- Acceso temporal: usar mecanismos de apertura temporal (Just‑In‑Time, JIT) para abrir el puerto solo cuando se necesita.
- Detección y bloqueo: activar protección contra intentos repetidos (fail2ban o reglas en firewall) y centralizar logs para generar alertas.
- Rotación y gestión de claves: controlar quién tiene acceso y rotar claves periódicamente.
  
3. ¿Qué mejoras harías si esto fuera **producción**? (resiliencia, autoscaling, observabilidad).
   
 Resiliencia y disponibilidad:
- Ejecutar instancias en varias zonas (zonas de disponibilidad) para tolerar fallos de zona.
- No tener una única VM crítica: usar grupos escalables (VM Scale Sets) o contenedores orquestados (AKS) para distribuir carga.
- Backups y plan de recuperación: snapshots y pruebas periódicas de restauración.
- Despliegues seguros: rolling updates o estrategias canary / blue‑green para minimizar riesgo al actualizar.
  
 Autoscaling:
- Escalado automático por métricas (CPU, latencia, o métricas de aplicación) con mínimos garantizados para evitar cero capacidad.
- Para cargas con estado, planificar cómo escalar sin perder datos (usar servicios gestionados o StatefulSets).
  
 Observabilidad (imprescindible)
- Centralizar métricas y logs (por ejemplo, un servicio de monitorización + alertas). Tener dashboards con latencias, errores y uso de recursos.
- Alertas con runbooks claros (qué hacer si hay caída, aumento de errores o picos de CPU).
- Instrumentar trazas básicas si la app es distribuida para localizar cuellos de botella.

---

## Créditos y material de referencia

- Azure, Terraform, IaC, LB y VMSS (docs oficiales) — revisa enlaces en clase.

# Mi Seguro · Organización Bassini

App para asegurados: ven sus pólizas de todas las compañías, sus cuotas y el estado de sus siniestros.
Publicada con GitHub Pages en https://org-bassini.github.io/miseguro/ (modo demostración: `?demo`).

- Usa la misma base de Supabase que el Portal de Productores (`config.js`, solo la clave pública).
- El asegurado solo lee sus datos con la función `app_datos()` (ver `app.sql`).
- El acceso lo da la oficina desde el portal: Oficina → App de asegurados.

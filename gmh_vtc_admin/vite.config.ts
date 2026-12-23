import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'
import { existsSync, readFileSync } from 'node:fs'
import { resolve } from 'node:path'

// https://vite.dev/config/
export default defineConfig(() => {
  const configPath = resolve(process.cwd(), '..', 'carto.local.json')
  const local = existsSync(configPath)
    ? JSON.parse(readFileSync(configPath, 'utf8')) as { CARTO_BASEMAP_API_KEY?: string }
    : {}
  const key = process.env.VITE_CARTO_BASEMAP_API_KEY ?? local.CARTO_BASEMAP_API_KEY ?? ''
  return {
    plugins: [react()],
    define: { 'import.meta.env.VITE_CARTO_BASEMAP_API_KEY': JSON.stringify(key) },
  }
})

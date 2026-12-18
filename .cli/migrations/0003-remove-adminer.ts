import { $ } from 'bun'
import type { Migration } from '#cli/migrations/tool/migrate'

export default {
  description: 'remove the Adminer container and its image, the database is browsed from a laptop',
  hosts: ['nas'],
  async done() {
    return (await $`docker ps -aq -f name=^database-adminer`.text()).trim() === ''
  },
  async up() {
    await $`docker rm -f ${(await $`docker ps -aq -f name=^database-adminer`.text()).trim()}`
    await $`docker image rm dockette/adminer:dg`.nothrow()
  },
} satisfies Migration

# NestJS + TypeORM Reference

Part 1 of `SKILL.md` applies as written. This file maps it onto NestJS: where each layer's files go,
how Nest's dependency injection is wired without breaking the import rules, and boilerplate.

## Project Structure

```
src/
├── main.ts                          # bootstrap: ValidationPipe, global filter, start listening
├── app.module.ts                    # root wiring: ConfigModule, DatabaseModule, provider modules, route modules
├── common/
│   ├── config/
│   │   ├── configuration.ts         # typed settings read from the environment (incl. <DEP>_PROVIDER)
│   │   └── env.validation.ts        # invalid environment fails at boot
│   ├── errors/
│   │   └── app.error.ts             # app-wide errors only (InternalError); no HTTP status here
│   ├── clock.ts                     # time source, swappable in tests
│   └── ports/
│       └── {dep}.port.ts            # interface + Symbol token for one external dependency
├── controllers/
│   ├── dto/
│   │   └── {domain}.dto.ts          # request/response classes (class-validator) + mapping from use case types
│   ├── guards/
│   │   └── {auth}.guard.ts          # authentication, per-route caller allowlists
│   ├── middleware/
│   │   └── all-exceptions.filter.ts # renders one { error: {...} } envelope for anything thrown
│   └── routes/
│       └── {domain}/
│           ├── {domain}.controller.ts   # HTTP handlers: parse, call use case, map result/error
│           └── {domain}.module.ts       # Nest module: declares the controller and the use cases it calls
├── application/
│   └── {domain}/                    # one business domain, e.g. member, asset, policy, grant
│       ├── {domain}.usecase.ts      # @Injectable() class + its own input/output/error types
│       └── {subgroup}.usecase.ts    # optional, e.g. member/invitation.usecase.ts
├── shared/
│   └── {rule}.ts                    # business logic or view types several domains need
└── infrastructure/
    ├── database/
    │   ├── database.module.ts       # @Global(): DataSource + every repository as a provider
    │   ├── data-source.ts           # DataSource options, also used by the TypeORM CLI
    │   ├── migrations/
    │   ├── entities/
    │   │   └── {table}.entity.ts    # TypeORM entities, all of them here
    │   └── repositories/
    │       └── {table}.repository.ts    # extends Repository<Entity>; queries only
    └── {dep}/                       # one folder per port
        ├── {dep}.module.ts          # @Global() factory: picks an implementation by <DEP>_PROVIDER
        ├── {vendor}.{dep}.ts        # real implementation, e.g. smtp.mail.ts
        └── log.{dep}.ts             # stand-in that behaves like the real thing
```

### Where the Nest module file lives

A Nest module lists its controller, so `{domain}.module.ts` sits next to the controller in
`controllers/routes/{domain}/`. If it sat in `application/{domain}/` it would import a controller,
and application would depend on controllers. `application/` holds plain `@Injectable()` use case
classes only; the route module registers them as providers:

```
controllers/routes/member/member.module.ts
    controllers: [MemberController]
    providers:   [MemberUsecase, InvitationUsecase]     ← imported from application/member/
```

Repositories and port implementations come from `@Global()` modules in `infrastructure/`, imported
once in `app.module.ts`. No route module imports `DatabaseModule` or a provider module, so
`controllers/routes` never imports `infrastructure/`.

### Imports and modules

NestJS 12 is ESM only: the project has `"type": "module"`, TypeScript uses `module: nodenext`, and a
relative import names the compiled file, ending in `.js` (`../../application/member/member.usecase.js`).
Use relative imports inside `src/`. The layer check also understands the `src/…` and `@/…` aliases,
but plain `tsc` doesn't rewrite them at runtime, so the scaffold doesn't use them; a different alias
is not checked at all.

### Tests

Tests use Node's own runner (`node:test` and `node:assert`): `{name}.test.ts` next to the code for
unit tests, `test/*.test.ts` for HTTP tests that start the app on a free port. `npm test` compiles
with `tsc` and runs every `*.test.js`. Ports are replaced by stand-ins that behave like the real thing.

---

## Naming Conventions

| What | Pattern | Example |
|---|---|---|
| Application module | business domain noun | `member/`, `grant/` (never `revoke/`, `lease/`) |
| Use case file / class | `{domain}.usecase.ts` / `{Domain}Usecase` | `member.usecase.ts` / `MemberUsecase` |
| Use case error | `{Domain}Error` with a `kind`, in the use case file | `MemberError('last_owner')` |
| Controller | `{domain}.controller.ts` / `{Domain}Controller` | `member.controller.ts` |
| Route module | `{domain}.module.ts` / `{Domain}Module`, in `controllers/routes/{domain}/` | `MemberModule` |
| DTO file / classes | `{domain}.dto.ts` / `{Action}{Resource}Request`, `...Response` | `InviteMemberRequest` |
| Entity | `{table}.entity.ts` / `{Resource}Entity` | `member.entity.ts` / `MemberEntity` |
| Repository | `{table}.repository.ts` / `{Resource}Repository` | `MemberRepository` |
| Port | `common/ports/{dep}.port.ts` / interface + `{DEP}` Symbol token | `MailService` + `MAIL` |
| Provider setting | `<DEP>_PROVIDER` | `MAIL_PROVIDER=smtp\|log` |

---

## Boilerplate Templates

### Port (`common/ports/mail.port.ts`)

```typescript
export const MAIL = Symbol('MAIL');

/** What the application needs, named by what it does, never by the vendor. */
export interface MailService {
  send(to: string, subject: string, body: string): Promise<void>;
}
```

### Provider factory (`infrastructure/mail/mail.module.ts`)

```typescript
import { Global, Module } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { MAIL } from '../../common/ports/mail.port.js';
import { LogMail } from './log.mail.js';
import { SmtpMail } from './smtp.mail.js';

@Global()
@Module({
  providers: [
    {
      provide: MAIL,
      inject: [ConfigService],
      // MAIL_PROVIDER picks the implementation; an unknown value fails at boot.
      useFactory: (config: ConfigService) => {
        switch (config.getOrThrow<string>('MAIL_PROVIDER')) {
          case 'smtp': return new SmtpMail(config.getOrThrow('SMTP_URL'));
          case 'log': return new LogMail();
          default: throw new Error('MAIL_PROVIDER must be smtp or log');
        }
      },
    },
  ],
  exports: [MAIL],
})
export class MailModule {}
```

### Entity (`infrastructure/database/entities/member.entity.ts`)

```typescript
import { Column, CreateDateColumn, Entity, PrimaryGeneratedColumn } from 'typeorm';

@Entity('members')
export class MemberEntity {
  @PrimaryGeneratedColumn('uuid') id!: string;
  @Column({ name: 'organization_id', type: 'uuid' }) organizationId!: string;
  @Column({ type: 'varchar' }) email!: string;
  @Column({ type: 'varchar' }) status!: string;
  @CreateDateColumn({ name: 'created_at', type: 'timestamptz' }) createdAt!: Date;
}
```

### Repository (`infrastructure/database/repositories/member.repository.ts`)

```typescript
import { Injectable } from '@nestjs/common';
import { DataSource, Repository } from 'typeorm';
import { MemberEntity } from '../entities/member.entity.js';

// Extends Repository<T>: create/save/find come for free. Add a method only for a query the base
// class can't express. Queries only: no business rules.
@Injectable()
export class MemberRepository extends Repository<MemberEntity> {
  constructor(dataSource: DataSource) {
    super(MemberEntity, dataSource.manager);
  }

  findInOrganization(organizationId: string, id: string) {
    return this.findOneBy({ organizationId, id });
  }
}
```

### Use case (`application/member/member.usecase.ts`)

```typescript
import { Inject, Injectable } from '@nestjs/common';
import { MAIL, MailService } from '../../common/ports/mail.port.js';
import { MemberRepository } from '../../infrastructure/database/repositories/member.repository.js';

/** The use case's own input and output types: never DTOs or entities. */
export interface SuspendMember { organizationId: string; memberId: string; actor: string }
export interface MemberView { id: string; email: string; status: string }

/** Why it failed, in business terms. Lives here, not in common/errors. */
export class MemberError extends Error {
  constructor(readonly kind: 'not_found' | 'not_allowed' | 'last_owner') { super(kind); }
}

@Injectable()
export class MemberUsecase {
  constructor(
    private readonly members: MemberRepository,     // repositories: concrete, from DatabaseModule
    @Inject(MAIL) private readonly mail: MailService, // everything else: a port token
  ) {}

  async suspend(input: SuspendMember): Promise<MemberView> {
    // 1. Business rules (rights, invariants)
    const member = await this.members.findInOrganization(input.organizationId, input.memberId);
    if (!member) throw new MemberError('not_found');
    // ... rules ...
    await this.mail.send(member.email, 'Suspended', '...');
    // 2. Convert the entity into the use case's own type
    return { id: member.id, email: member.email, status: 'suspended' };
  }
}
```

### DTO (`controllers/dto/member.dto.ts`)

```typescript
import { IsUUID } from 'class-validator';
import { MemberView } from '../../application/member/member.usecase.js';

export class SuspendMemberParams {
  @IsUUID() organizationId!: string;
  @IsUUID() memberId!: string;
}

export class MemberResponse {
  id!: string;
  email!: string;
  status!: string;

  static from(view: MemberView): MemberResponse {
    return Object.assign(new MemberResponse(), view);
  }
}
```

### Controller (`controllers/routes/member/member.controller.ts`)

```typescript
import { ConflictException, Controller, ForbiddenException, NotFoundException, Param, Post } from '@nestjs/common';
import { MemberError, MemberUsecase } from '../../../application/member/member.usecase.js';
import { MemberResponse, SuspendMemberParams } from '../../dto/member.dto.js';

@Controller('organizations/:organizationId/members')
export class MemberController {
  constructor(private readonly members: MemberUsecase) {}

  @Post(':memberId/suspend')
  async suspend(@Param() params: SuspendMemberParams): Promise<MemberResponse> {
    try {
      const view = await this.members.suspend({ ...params, actor: 'from-guard' });
      return MemberResponse.from(view);
    } catch (error) {
      // Map business errors to HTTP here; anything else reaches the global filter as a 500.
      if (error instanceof MemberError) {
        if (error.kind === 'not_found') throw new NotFoundException('not_found');
        if (error.kind === 'not_allowed') throw new ForbiddenException('forbidden');
        if (error.kind === 'last_owner') throw new ConflictException('last_owner');
      }
      throw error;
    }
  }
}
```

### Route module (`controllers/routes/member/member.module.ts`)

```typescript
import { Module } from '@nestjs/common';
import { MemberUsecase } from '../../../application/member/member.usecase.js';
import { MemberController } from './member.controller.js';

@Module({
  controllers: [MemberController],
  providers: [MemberUsecase],
})
export class MemberModule {}
```

Register `MemberModule` in `app.module.ts`. `app.module.ts` and `main.ts` are the only files outside
`controllers/` that may import from it.

---

## Adding a New Domain — Checklist

1. Entity + repository under `infrastructure/database/` (skip if they exist), and a migration.
2. A port in `common/ports/` and its implementations + factory in `infrastructure/{dep}/` for any
   new external dependency; import the factory module once in `app.module.ts`.
3. `application/{domain}/{domain}.usecase.ts`: own input/output/error types, business rules,
   repositories and port tokens injected.
4. `controllers/dto/{domain}.dto.ts`, `controllers/routes/{domain}/{domain}.controller.ts` and
   `{domain}.module.ts`; register the module in `app.module.ts`.
5. `{domain}.usecase.test.ts` next to the use case (ports replaced by stand-ins that behave like the
   real thing) and an HTTP test under `test/`.
6. Run `scripts/check-layers.sh`.

---

## Common Violations to Flag

| Violation | Fix |
|---|---|
| `DataSource`, query builder or raw SQL in a `*.usecase.ts` | Move it into a repository under `infrastructure/database/repositories/` |
| Business `if/else` in a controller | Move it to the use case |
| A controller or route module importing from `infrastructure/` | Inject the use case; repositories reach use cases through the global `DatabaseModule` |
| A use case importing another domain's use case, or another use case file of its own domain | Move the shared part to `shared/` (rule) or `infrastructure/` (query, client), or duplicate it |
| `{domain}.module.ts` placed in `application/` | Move it to `controllers/routes/{domain}/` |
| A use case returning an entity or a DTO | Return the use case's own type; the controller maps it to a DTO |
| A vendor SDK (AWS, Stripe, Keycloak…) imported outside `infrastructure/` | Put it behind a port in `common/ports/` with an implementation in `infrastructure/{dep}/` |
| A use case injecting a concrete provider class instead of the port token | Inject the token with `@Inject(TOKEN)` |
| An HTTP status or Nest HTTP exception thrown from `application/` | Throw `{Domain}Error`; the controller maps it |

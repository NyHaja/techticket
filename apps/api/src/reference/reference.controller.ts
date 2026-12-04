import { Controller, Get } from '@nestjs/common';
import { ReferenceService } from './reference.service.js';

// Référentiels des formulaires : tout utilisateur connecté (pas de @Roles)
@Controller()
export class ReferenceController {
    constructor(private readonly reference: ReferenceService) {}

    @Get('categories')
    findCategories() {
        return this.reference.findCategories();
    }

    @Get('priorities')
    findPriorities() {
        return this.reference.findPriorities();
    }
}
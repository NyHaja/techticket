import { Injectable } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service.js';

@Injectable()
export class ReferenceService {
    constructor(private readonly prisma: PrismaService) {}

    // Seules les catégories actives sont proposées dans le formulaire
    findCategories() {
        return this.prisma.category.findMany({
            where: { active: true },
            select: { id: true, name: true },
            orderBy: { name: 'asc' },
        });
    }

    // Du plus urgent (niveau 1) au moins urgent (niveau 4)
    findPriorities() {
        return this.prisma.priority.findMany({
            select: { id: true, label: true, level: true, targetHours: true },
            orderBy: { level: 'asc' },
        });
    }
}
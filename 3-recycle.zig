const std = @import("std");

const Header = struct {
    len: usize,
    free: bool,
};

const HEADER_ALIGNEMENT = std.mem.Alignment.of(Header);

const AllocateurRecycle = struct {
    buffer: []u8,
    next: usize,

    /// Crée un allocateur à recyclage gérant la zone de mémoire délimitée
    /// par la tranche `buffer`.
    fn init(buffer: []u8) AllocateurRecycle {
        return .{
            .buffer = buffer,
            .next = 0,
        };
    }

    /// Retourne l'interface générique d'allocateur correspondant à
    /// cet allocateur à recyclage.
    ///*/// DOONE
    fn allocator(self: *AllocateurRecycle) std.mem.Allocator {
        return .{
            .ptr = self,
            .vtable = &.{
                .alloc = alloc,
                .free = free,
                .resize = std.mem.Allocator.noResize,
                .remap = std.mem.Allocator.noRemap,
            },
        };
    }
    ///*/// DOONE
    /// Tente d'allouer un bloc de mémoire de `len` octets dont l'adresse
    /// est alignée suivant `alignment`. Retourne un pointeur vers le début
    /// du bloc alloué, ou `null` pour indiquer un échec d'allocation.
    fn alloc(
        ctx: *anyopaque,
        len: usize,
        alignment: std.mem.Alignment,
        return_address: usize,
    ) ?[*]u8 {
        // le paramètre `return_address` peut être ignoré dans ce contexte
        _ = return_address;

        // récupère un pointeur vers l'instance de notre allocateur
        const self: *AllocateurRecycle = @ptrCast(@alignCast(ctx));

        // par la suite, `self.buffer` et `self.next` désignent les deux
        // champs de l'allocateur

        //FIRST ON CALCULE LA TAILLE DU HEADER (EN OCTETS)
        const HEADER_ALIGN = HEADER_ALIGNEMENT.toByteUnits();
        const HEADER_SIZE = @sizeOf(Header); //TAILLE TOT

        _ = alignment; //pr eviter bug de non usage

        ///////////////////CAS 1 ON  HER HE A ALLOUER QQCH DE LIBRE, ON A PAS REMPLI LE BUFFER /////////////////////
        //CHERCHE AU DEBUT DU BUFFER PR VOIR SI YA DE L ESPACE LIBRE EN UTILISANT CURRENT_INDEX COMME REFERENCE DE POSITION
        var current_index: usize = 0; //CA C'EST L OFFSET AU DEBUT

        while (current_index < self.next) { //SELF -NEXT === JUSQUOU LE BUFFER EST FILLED
            ///////IMPORTANT IL FAUT ALIGNER CURRENT_INDEX SUR UN HEADER POUR AVOIR ACCES A LA STRUCT ET LIRE SON ETAT+LEN
            const HEADER_INDEX = std.mem.alignForward(usize, current_index, HEADER_ALIGN); //ALIGNED

            // BREAK CASE SI LA FIN DU HEADER DEBORDE LE NEXT, ALORS IL EST MM PAS COMPLET STOP
            if (HEADER_INDEX + HEADER_SIZE > self.next) break;

            ///////////////STEP DE CONSTRUCTION DU POINTER VERS LE HEADR/////////////////////////3
            const SLICE_HEADER = self.buffer[HEADER_INDEX .. HEADER_INDEX + HEADER_SIZE]; //CREER LE SLICES
            const POINTER_HEADER = SLICE_HEADER.ptr; //POINTEUR U8 VERS LE SLICE
            const ALIGNED_PTR_HEADER: *Header = @ptrCast(@alignCast(POINTER_HEADER)); //ALIGNER TT CA ET TYPER EN POINTER DE HEADER

            //LA OU COMMENNCET LES DATA (JUSTE APRES HEADER)
            const DATA_START_INDEX = HEADER_INDEX + HEADER_SIZE;

            //SIDE STEP ->>> EST CE QUON VA LE RECYLCER OR NO
            const IS_FREE = ALIGNED_PTR_HEADER.*.free;
            const enough_space = ALIGNED_PTR_HEADER.*.len >= len;

            if (IS_FREE and enough_space) {
                //ON A TROUVE UN BLOC RECYCLABLE DONC ON CHANGE SON STATE EN NOT FREE ET ON RETOURNE UN POINTEUR VERS THAT SLICE
                ALIGNED_PTR_HEADER.*.free = false;
                const DATA_SLICE = self.buffer[DATA_START_INDEX .. DATA_START_INDEX + len];
                return DATA_SLICE.ptr;
            }

            ////CHECL NEXT BLOCK
            current_index = DATA_START_INDEX + ALIGNED_PTR_HEADER.*.len;
        }

        /////////////////////// AT THIS POINT IL N Y AVAIT AUCUN BLOC A RECYCLER ///////////////////////////////

        //ON CALCULE OU PLACER LE NEXT HEADER + DATA
        const HEADER_INDEX = std.mem.alignForward(usize, self.next, HEADER_ALIGN);
        const DATA_INDEX = HEADER_INDEX + HEADER_SIZE;
        const END_DATA_INDEX = DATA_INDEX + len; //ICI ON INDIQUE OU VA TERMINER CE BLOC POUR QUON VERIFIE ENSUIT SI ON DEBORDE PAS

        if (END_DATA_INDEX > self.buffer.len) return null; //SI ON EST A LA FIN DU BUFFER + DEBORDE ALORS ON ALLOUE PAS POUR CE BLOC DE TELLE SIZE

        const new_header_slice = self.buffer[HEADER_INDEX .. HEADER_INDEX + HEADER_SIZE];
        const new_header_bytes_ptr = new_header_slice.ptr;
        const header_ptr: *Header = @ptrCast(@alignCast(new_header_bytes_ptr));

        ////INST LE HEADER
        header_ptr.* = .{
            .len = len,
            .free = false,
        };
        self.next = END_DATA_INDEX; //METTRE COMME ATT LA FIN DU BLOC CELLE QUON AVAIT CALCULE JUSTE AVANT
        const DATA_SLICE_UPDT = self.buffer[DATA_INDEX..END_DATA_INDEX];
        return DATA_SLICE_UPDT.ptr;
    }

    /// Récupère l'en-tête associé à l'allocation débutant à l'adresse `ptr`.
    fn getHeader(ptr: [*]u8) *Header {
        const SIZEOF_HEADER = @sizeOf(Header); //GETS THE SIZE OF HEADER
        const HEADER_B_ADD: [*]u8 = ptr - SIZEOF_HEADER; //ON GET LA NOUVELLES ADDRESSE QUI POINTE AU DEBUT DU HEADER EN SOUSTRAYANT SA TAILLE -> RETOUR AU DEBUT
        //ATP ON GARANTI L'ALIGNEMENT
        return @ptrCast(@alignCast(HEADER_B_ADD));
    }

    ///POUR MARQUER FREE UN BLOC ANCIENNEMENT UTILISE
    fn free(
        ctx: *anyopaque,
        buf: []u8, ///////THIS IS A LIBERER C LE SLICE DONNE DS ALLOC
        alignment: std.mem.Alignment, //L ALIGNEMENT
        return_address: usize, // A IGNORE ANYWAYS
    ) void {
        // les paramètres `ctx`, `alignment` et `return_address`
        // peuvent être ignorés dans ce contexted
        _ = ctx;
        _ = alignment;
        _ = return_address;

        const header = AllocateurRecycle.getHeader(buf.ptr); // ON DEMARRE DES DATA PR REMONTER VERS LE HEADER
        header.free = true; // ARRIVE AU HEADER CHANGE STATE VERS FREE (TRUE
    }
};

const expect = std.testing.expect;
const expectEqual = std.testing.expectEqual;

test "allocations simples" {
    var buffer: [128]u8 = undefined;
    var recycle = AllocateurRecycle.init(&buffer);
    const allocator = recycle.allocator();

    const a = try allocator.create(u8);
    const b = try allocator.create(u8);
    const c = try allocator.create(u8);
    const d = try allocator.create(u8);

    try expect(@intFromPtr(a) + 1 <= @intFromPtr(b));
    try expect(@intFromPtr(b) + 1 <= @intFromPtr(c));
    try expect(@intFromPtr(c) + 1 <= @intFromPtr(d));

    a.* = 4;
    b.* = 5;
    c.* = 6;
    d.* = 7;

    try expectEqual(4, a.*);
    try expectEqual(5, b.*);
    try expectEqual(6, c.*);
    try expectEqual(7, d.*);

    allocator.destroy(c);

    const e = try allocator.create(u8);
    try expectEqual(c, e);

    const f = try allocator.create(u8);
    try expect(@intFromPtr(d) + 1 <= @intFromPtr(f));
}

test "allocations à plusieurs octets" {
    var buffer: [128]u8 = undefined;
    var recycle = AllocateurRecycle.init(&buffer);
    const allocator = recycle.allocator();

    const a = try allocator.create(u8);
    const b = try allocator.create(u64);
    const c = try allocator.create(u8);
    const d = try allocator.create(u16);

    try expect(@intFromPtr(a) + 1 <= @intFromPtr(b));
    try expect(@intFromPtr(b) + 8 <= @intFromPtr(c));
    try expect(@intFromPtr(c) + 1 <= @intFromPtr(d));

    a.* = 4;
    b.* = 5;
    c.* = 6;
    d.* = 7;

    try expectEqual(4, a.*);
    try expectEqual(5, b.*);
    try expectEqual(6, c.*);
    try expectEqual(7, d.*);

    allocator.destroy(a);
    allocator.destroy(b);
    allocator.destroy(c);
    allocator.destroy(d);

    const e = try allocator.create(u24);
    try expectEqual(@intFromPtr(b), @intFromPtr(e));

    const f = try allocator.create(u16);
    try expectEqual(@intFromPtr(d), @intFromPtr(f));

    const g = try allocator.create(u16);
    try expect(@intFromPtr(d) + 2 <= @intFromPtr(g));
}

test "allocation de tableaux" {
    var buffer: [128]u8 = undefined;
    var recycle = AllocateurRecycle.init(&buffer);
    const allocator = recycle.allocator();

    const a = try allocator.alloc(u8, 1);
    const b = try allocator.alloc(u32, 10);
    const c = try allocator.create(u64);

    try expect(@intFromPtr(&a[0]) + 1 <= @intFromPtr(&b[0]));
    try expectEqual(10, b.len);
    try expect(@intFromPtr(&b[9]) + 4 <= @intFromPtr(c));

    allocator.free(b);

    const d = try allocator.alloc(u64, 4);
    try expectEqual(@intFromPtr(b.ptr), @intFromPtr(d.ptr));
}

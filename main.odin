package main

import t "termcl"
import tb "termcl/term"
import "core:fmt"
import "core:strings"
import "core:encoding/json"
import "core:os"

SAVE_PATH :: "grades.json"

Grade :: enum {
    HD, D, CR, P, PX, PS, F,
}

Deliverable :: struct {
    name : string,
    weight: uint,
    mark : uint,
    grade : Grade,
}

Course :: struct {
    name : string,
    grade : Grade,
    wam : uint,
    year: uint,
    available: uint,
    semester: uint,
    deliverables : [dynamic]Deliverable,
}

View :: enum {
    Grid,
    Detail,
}

Semester_Slot :: struct {
    year, sem: uint
}

// --- Save/Load types ---

Save_Deliverable :: struct {
    name:   string,
    weight: uint,
    mark:   uint,
    grade:  Grade,
}

Save_Course :: struct {
    name:         string,
    grade:        Grade,
    wam:          uint,
    year:         uint,
    available:    uint,
    semester:     uint,
    deliverables: []Save_Deliverable,
}

save_courses :: proc(courses: []Course) -> bool {
    save_data := make([]Save_Course, len(courses))
    defer {
        for &sc in save_data {
            delete(sc.deliverables)
        }
        delete(save_data)
    }

    for c, i in courses {
        delivs := make([]Save_Deliverable, len(c.deliverables))
        for d, j in c.deliverables {
            delivs[j] = Save_Deliverable{
                name   = d.name,
                weight = d.weight,
                mark   = d.mark,
                grade  = d.grade,
            }
        }
        save_data[i] = Save_Course{
            name         = c.name,
            grade        = c.grade,
            wam          = c.wam,
            year         = c.year,
            available    = c.available,
            semester     = c.semester,
            deliverables = delivs,
        }
    }

    data, err := json.marshal(save_data, {pretty = true})
    if err != nil do return false
    defer delete(data)

    return os.write_entire_file(SAVE_PATH, data) == nil
}

load_courses :: proc() -> (courses: [dynamic]Course, ok: bool) {
    data, read_err := os.read_entire_file_from_path(SAVE_PATH, context.allocator)
    if read_err != nil do return {}, false
    defer delete(data)

    save_data: []Save_Course
    err := json.unmarshal(data, &save_data)
    if err != nil do return {}, false
    defer {
        for &sc in save_data {
            delete(sc.deliverables)
        }
        delete(save_data)
    }

    courses = make([dynamic]Course)
    for sc in save_data {
        c := Course{
            name      = strings.clone(sc.name),
            grade     = sc.grade,
            wam       = sc.wam,
            year      = sc.year,
            available = sc.available,
            semester  = sc.semester,
        }

        for sd in sc.deliverables {
            append(&c.deliverables, Deliverable{
                name   = strings.clone(sd.name),
                weight = sd.weight,
                mark   = sd.mark,
                grade  = sd.grade,
            })
        }

        append(&courses, c)
    }

    return courses, true
}

// Dimensions for each course cell in the grid
CELL_WIDTH  :: 18
CELL_HEIGHT :: 4
GRID_COLS   :: 5

draw_main_box :: proc(screen: ^t.Screen, x, y, w, h: uint) {
    t.move_cursor(screen, y, x)
    t.write(screen, "┌")
    title := " Julian's TUI Grade Calculator "
    t.write(screen, title)
    for i in uint(len(title))..<w-2 { t.write(screen, "─") }
    t.write(screen, "┐")

    for row in 1..<h-1 {
        t.move_cursor(screen, y + row, x)
        t.write(screen, "│")
        t.move_cursor(screen, y + row, x + w - 1)
        t.write(screen, "│")
    }

    t.move_cursor(screen, y + h - 1, x)
    t.write(screen, "└")
    for i in 0..<w-2 { t.write(screen, "─") }
    t.write(screen, "┘")
}

draw_box :: proc(s: ^t.Screen, x, y, w, h: uint, selected: bool = false) {
    if selected {
        t.set_color_style(s, .Cyan, nil)
        t.set_text_style(s, {.Bold})
    }

    t.move_cursor(s, y, x)
    t.write(s, "┌")
    for _ in 0..<w-2 { t.write(s, "─") }
    t.write(s, "┐")

    for row in 1..<h-1 {
        t.move_cursor(s, y + row, x)
        t.write(s, "│")
        t.move_cursor(s, y + row, x + w - 1)
        t.write(s, "│")
    }

    t.move_cursor(s, y + h - 1, x)
    t.write(s, "└")
    for _ in 0..<w-2 { t.write(s, "─") }
    t.write(s, "┘")

    if selected {
        t.reset_styles(s)
    }
}

draw_course_cell :: proc(s: ^t.Screen, course: Course, x, y: uint, selected: bool = false) {
    draw_box(s, x, y, CELL_WIDTH, CELL_HEIGHT, selected)

    t.move_cursor(s, y + 1, x + 1)
    if selected {
        t.set_color_style(s, .Cyan, nil)
    }
    t.set_text_style(s, {.Bold})
    t.write(s, course.name)
    t.reset_styles(s)

    t.move_cursor(s, y + 2, x + 1)
    buf: [64]byte
    grade_str := fmt.bprintf(buf[:], "WAM: %d  %v", course.wam, course.grade)
    t.write(s, grade_str)
}

draw_semester_row :: proc(
    s: ^t.Screen,
    courses: []Course,
    year, sem, start_y: uint,
    sel_row_match: bool,
    sel_col: uint,
) {
    t.move_cursor(s, start_y, 1)
    t.set_text_style(s, {.Bold, .Italic})
    buf: [64]byte
    header := fmt.bprintf(buf[:], "Year %d | Semester %d", year, sem)
    t.write(s, header)
    t.reset_styles(s)

    col: uint = 0
    for &course in courses {
        if course.year == year && course.semester == sem {
            x := 1 + col * CELL_WIDTH
            is_selected := sel_row_match && col == sel_col
            draw_course_cell(s, course, x, start_y + 1, is_selected)
            col += 1
            if col >= GRID_COLS do break
        }
    }
}

draw_detail_window :: proc(s: ^t.Screen, course: Course, x, y, w, h: uint) {
    draw_box(s, x, y, w, h)

    t.move_cursor(s, y + 1, x + 2)
    t.set_text_style(s, {.Bold})
    t.write(s, course.name)
    t.reset_styles(s)

    t.move_cursor(s, y + 3, x + 2)
    buf: [128]byte
    t.write(s, fmt.bprintf(buf[:], "Grade:           %v", course.grade))

    t.move_cursor(s, y + 4, x + 2)
    t.write(s, fmt.bprintf(buf[:], "WAM:             %d", course.wam))

    t.move_cursor(s, y + 5, x + 2)
    t.write(s, fmt.bprintf(buf[:], "Available marks: %d", course.available))

    t.move_cursor(s, y + 6, x + 2)
    t.write(s, fmt.bprintf(buf[:], "Year:            %d  Semester: %d", course.year, course.semester))

    t.move_cursor(s, y + 8, x + 2)
    t.set_text_style(s, {.Bold})
    t.write(s, "Deliverables")
    t.reset_styles(s)

    t.move_cursor(s, y + 9, x + 2)
    t.write(s, "Name         weight   mark   grade")
    t.move_cursor(s, y + 10, x + 2)
    t.write(s, "──────────────────────────────────")

    if len(course.deliverables) == 0 {
        t.move_cursor(s, y + 11, x + 2)
        t.set_text_style(s, {.Dim})
        t.write(s, "(none)")
        t.reset_styles(s)
    } else {
        for d, i in course.deliverables {
            t.move_cursor(s, y + 11 + uint(i), x + 2)
            mark := fmt.tprintf("%d", d.mark)
            t.write(s, fmt.bprintf(buf[:],
                "%-16s %2d    %3s      %v",
                d.name, d.weight, mark, d.grade,
            ))
        }
    }

    t.move_cursor(s, y + h - 2, x + 2)
    t.set_text_style(s, {.Dim})
    t.write(s, "ESC to go back")
    t.reset_styles(s)
}

build_slots :: proc(courses: []Course) -> [dynamic]Semester_Slot {
    slots: [dynamic]Semester_Slot
    outer: for year in 1..=4 {
        for sem in 1..=2 {
            for &c in courses {
                if c.year == uint(year) && c.semester == uint(sem) {
                    append(&slots, Semester_Slot{uint(year), uint(sem)})
                    continue outer
                }
            }
        }
    }
    return slots
}

refresh_slots :: proc(slots: ^[dynamic]Semester_Slot, courses: []Course) {
    clear(slots)
    outer: for year in 1..=4 {
        for sem in 1..=2 {
            for &c in courses {
                if c.year == uint(year) && c.semester == uint(sem) {
                    append(slots, Semester_Slot{uint(year), uint(sem)})
                    continue outer
                }
            }
        }
    }
}

count_in_slot :: proc(courses: []Course, slot: Semester_Slot) -> uint {
    n: uint = 0
    for &c in courses {
        if c.year == slot.year && c.semester == slot.sem {
            n += 1
            if n >= GRID_COLS do break
        }
    }
    return n
}

get_course_at :: proc(courses: []Course, slot: Semester_Slot, col: uint) -> ^Course {
    idx: uint = 0
    for &c in courses {
        if c.year == slot.year && c.semester == slot.sem {
            if idx == col do return &c
            idx += 1
        }
    }
    return nil
}

main :: proc() {
    screen := t.init_screen(tb.VTABLE)
    defer t.destroy_screen(&screen)
    t.set_term_mode(&screen, .Cbreak)

    // Load saved data, or fall back to empty
    courses, load_ok := load_courses()
    if !load_ok {
        courses = make([dynamic]Course)

        // Seed default data on first run
        append(&courses, Course{ name = "COMP1100", grade = .HD, wam = 92, year = 1, semester = 1 })
        append(&courses, Course{ name = "MATH1005", grade = .D,  wam = 78, year = 1, semester = 1 })
        append(&courses, Course{ name = "COMP1110", grade = .CR, wam = 68, year = 1, semester = 1 })
        append(&courses, Course{ name = "STAT1008", grade = .P,  wam = 55, year = 1, semester = 1 })
        append(&courses, Course{ name = "COMP2100", grade = .HD, wam = 88, year = 1, semester = 2 })
        append(&courses, Course{ name = "COMP2300", grade = .D,  wam = 75, year = 1, semester = 2 })
        append(&courses, Course{ name = "COMP4703", grade = .HD, wam = 85, year = 2, semester = 1 })

        append(&courses[0].deliverables, Deliverable{
            name = "Assignment 1", weight = 20, mark = 67, grade = .CR,
        })
        append(&courses[0].deliverables, Deliverable{
            name = "Assignment 2", weight = 20, mark = 100, grade = .HD,
        })
        append(&courses[0].deliverables, Deliverable{
            name = "Assignment 3", weight = 20, mark = 50, grade = .PX,
        })
    }

    defer {
        for &c in courses {
            delete(c.deliverables)
        }
        delete(courses)
    }

    slots := build_slots(courses[:])
    defer delete(slots)

    // State
    sel_row: uint = 0
    sel_col: uint = 0
    view := View.Grid
    status_msg: string = ""

    main_loop: for {
        termsize := t.get_term_size()
        t.clear(&screen, .Everything)
        t.hide_cursor(true)
        draw_main_box(&screen, 0, 0, termsize.w, termsize.h)

        switch view {
            case .Grid:
                row_y: uint = 2
                for slot, i in slots {
                    is_sel_row := uint(i) == sel_row
                    draw_semester_row(
                        &screen, courses[:],
                        slot.year, slot.sem, row_y,
                        is_sel_row, sel_col,
                    )
                    row_y += CELL_HEIGHT + 2
                }

                // Status bar
                t.move_cursor(&screen, termsize.h - 2, 2)
                if len(status_msg) > 0 {
                    t.set_color_style(&screen, .Green, nil)
                    t.write(&screen, status_msg)
                    t.reset_styles(&screen)
                    status_msg = ""
                } else {
                    t.set_text_style(&screen, {.Dim})
                    t.write(&screen, "HJKL/Arrows: navigate | Enter: open | S: save | Q: quit")
                    t.reset_styles(&screen)
                }

            case .Detail:
                row_y: uint = 2
                for slot, i in slots {
                    is_sel_row := uint(i) == sel_row
                    draw_semester_row(
                        &screen, courses[:],
                        slot.year, slot.sem, row_y,
                        is_sel_row, sel_col,
                    )
                    row_y += CELL_HEIGHT + 2
                }
                course := get_course_at(courses[:], slots[sel_row], sel_col)
                if course != nil {
                    dw: uint = 50
                    dh: uint = 20
                    dx := termsize.w / 2 - dw / 2
                    dy := termsize.h / 2 - dh / 2
                    draw_detail_window(&screen, course^, dx, dy, dw, dh)
                }
        }

        t.blit(&screen)

        // Input
        kb_input, kb_ok := t.read(&screen).(t.Keyboard_Input)
        if !kb_ok do continue

        switch view {
            case .Grid:
                #partial switch kb_input.key {
                case .Q:
                    t.clear(&screen, .Everything)
                    t.move_cursor(&screen, 0, 0)
                    break main_loop

                case .S:
                    if save_courses(courses[:]) {
                        status_msg = "Saved to grades.json!"
                    } else {
                        status_msg = "Save failed!"
                    }

                case .Arrow_Up, .K:
                    if sel_row > 0 {
                        sel_row -= 1
                        max_col := count_in_slot(courses[:], slots[sel_row])
                        if max_col > 0 && sel_col >= max_col {
                            sel_col = max_col - 1
                        }
                    }

                case .Arrow_Down, .J:
                    if sel_row < uint(len(slots)) - 1 {
                        sel_row += 1
                        max_col := count_in_slot(courses[:], slots[sel_row])
                        if max_col > 0 && sel_col >= max_col {
                            sel_col = max_col - 1
                        }
                    }

                case .Arrow_Left, .H:
                    if sel_col > 0 do sel_col -= 1

                case .Arrow_Right, .L:
                    max_col := count_in_slot(courses[:], slots[sel_row])
                    if sel_col < max_col - 1 do sel_col += 1

                case .Enter:
                    view = .Detail
                }

            case .Detail:
                #partial switch kb_input.key {
                case .Escape:
                    view = .Grid
                case .S:
                    if save_courses(courses[:]) {
                        status_msg = "Saved to grades.json!"
                    }
                case .Q:
                    t.clear(&screen, .Everything)
                    t.move_cursor(&screen, 0, 0)
                    break main_loop
                }
        }
    }
}

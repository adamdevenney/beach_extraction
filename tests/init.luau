--!strict
-- Tests: runs every *.spec module below it and reports each case. See ARCHITECTURE.md for how to run it.
-- A spec returns a table of case name -> function. A case fails by raising an error, normally through assert.

export type Report = { passed: number, failed: number, failures: { string } }

local Tests = {}

function Tests.run(): Report
	local report: Report = { passed = 0, failed = 0, failures = {} }
	for _, module in script:GetChildren() do
		if not module:IsA("ModuleScript") or not string.match(module.Name, "%.spec$") then
			continue
		end
		local cases = (require :: any)(module) :: { [string]: () -> () }
		local names = {}
		for name in cases do
			table.insert(names, name)
		end
		table.sort(names)
		for _, name in names do
			local ok, err = pcall(cases[name])
			if ok then
				report.passed += 1
			else
				report.failed += 1
				table.insert(report.failures, `{module.Name} > {name}: {err}`)
				warn(`[Tests] FAIL {module.Name} > {name}: {err}`)
			end
		end
	end
	print(`[Tests] {report.passed} passed, {report.failed} failed`)
	return report
end

return Tests

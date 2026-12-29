# Último recurso si un admin perdió el celular y los códigos de respaldo y no
# hay otro Super Admin que pueda reiniciarle la verificación desde el panel:
#   bin/rails "admin:reset_two_factor[email@ejemplo.com]"
namespace :admin do
  desc 'Reinicia la verificación en dos pasos de un admin (vuelve a activarla al entrar)'
  task :reset_two_factor, [:email] => :environment do |_task, args|
    email = args[:email].to_s.strip.downcase
    abort 'Uso: bin/rails "admin:reset_two_factor[email]"' if email.blank?

    user = User.find_by(email: email)
    abort "No hay ningún admin con el email #{email}" unless user

    user.reset_two_factor!
    puts "Listo: #{email} va a activar la verificación en dos pasos de nuevo la próxima vez que entre."
  end
end
